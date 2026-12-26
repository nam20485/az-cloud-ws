# 02 — Architecture Guide

Companion to [`01-design.md`](01-design.md). Describes the component topology, resource graph, boot/re-provision state machines, session/process architecture, and operational data flows of `az-cloud-ws`.

---

## 1. System Context

```mermaid
flowchart LR
    subgraph Local["Local machine — Debian 13 KDE Plasma (Wayland)"]
        M1["OMEN 32 OLED #1 (DP-2)<br/>HDR10 enabled"]
        M2["OMEN 32 OLED #2 (DP-3)<br/>HDR10 enabled"]
        ML["Moonlight Qt 6.2.0 (native build)<br/>Qt 6 Wayland, radeonsi<br/>RX 6700 XT HEVC Main10 decode"]
        CLI["ws.ps1 / AzCloudWs module<br/>(pwsh on Debian 13)"]
        TF["terraform (azurerm)<br/>local state"]
        M1 --- ML
        M2 --- ML
        CLI --> TF
        CLI --> AZCLI["Azure CLI (az)"]
    end

    subgraph Azure["Azure — subscription (credits), primary region eastus"]
        subgraph RG["Resource group rg-az-cloud-ws"]
            NSG["NSG: source IP allowlist only<br/>TCP 22, 47984/47989/48010<br/>UDP 47998-48000/48002/48010<br/>(47990 blocked externally)"]
            PIP["Standard Static Public IP"]
            VNET["VNet + Subnet"]
            VM["Spot Linux VM<br/>Standard_NV12ads_V710_v5<br/>Secure Boot off / vTPM off<br/>eviction_policy=Deallocate<br/>max_bid_price=-1"]
            OSD["Premium SSD P30 OS disk<br/>1 TiB, 5,000 IOPS / 200 MB/s<br/>persistent managed disk"]
            TMP["Local NVMe 768 GiB<br/>/mnt/scratch (disposable caches only)"]
            HOME["Premium SSD v2 /home disk<br/>512 GiB, 22,800 IOPS / 540 MB/s<br/>prevent_destroy=true<br/>no-delete plan guard"]
        end
        NSG --> PIP
        PIP --> VM
        VNET --- VM
        VM --- OSD
        VM --- TMP
        VM --- HOME
    end

    ML -- "HEVC Main10 / HDR10 over UDP+TCP<br/>(Moonlight ports, direct public IP)" --> NSG
    CLI -- "SSH: admin, status, restart<br/>SSH -L 47990 tunnel for pairing UI" --> NSG
```

**Design boundary:** Azure manages compute allocation, host failover placement on restart, disk durability, and image hosting. Everything inside the guest — desktop stack, EDID override, GRID driver, Sunshine service, and display mode — is reproduced deterministically from the repository. Only two durable state surfaces exist outside the repository:

1. The **persistent `/home` managed disk** (user data, repos, credentials stored by user inside their home).
2. The **Terraform state file** (local `infra/terraform/terraform.tfstate`, gitignored) tracking Azure resource IDs. `/home` is *never* recreated from Terraform state loss — if local state is lost, `ws.ps1` adopts/imports by deterministic resource names/tags before acting.

---

## 2. Resource Graph (Terraform `azurerm`)

Resource names derive from a short `name_prefix` default `"ws"` and `environment` tag. Resource group location is fixed to `location` (default `westus3`); `/home` disk must live in the **same region** as the VM.

| Terraform resource | Key configuration | Depends on / lifecycle notes |
|---|---|---|
| `azurerm_resource_group.rg` | `name = "rg-${var.name_prefix}"`, `location = var.location` | Root grouping. Not destroyed by `down`/`reprovision`. |
| `azurerm_virtual_network.vnet` | `/16` or `/24` CIDR (default `10.42.0.0/16`) | Stable private subnet. |
| `azurerm_subnet.subnet` | `/24` (default `10.42.1.0/24`) | Dedicated to workstation NIC(s). |
| `azurerm_network_security_group.nsg` | Inbound rules from `var.allowed_source_cidrs` only (table in §5 of design doc) | No inbound rule for 47990. Outbound allow all (default). |
| `azurerm_public_ip.pip` | `allocation_method = "Static"`, `sku = "Standard"` (static IP stays allocated across deallocate/start cycles; $0.005/h standing cost) | Outputs `ip_address`. |
| `azurerm_network_interface.nic` | `ip_configuration` private dynamic/static in subnet + public IP, `enable_accelerated_networking = true` | Accelerated Networking supported on `NVadsA10_v5`. |
| `azurerm_network_interface_security_group_association.nsga` | NIC ↔ NSG | — |
| `azurerm_managed_disk.home` | `create_option = "Empty"`, `storage_account_type = "PremiumV2_LRS"`, `disk_size_gb = 512`, `disk_iops_read_write = 22800`, `disk_mbps_read_write = 540` | **`lifecycle { prevent_destroy = true }`**. Never passed to `terraform destroy` in CLI workflows. |
| `azurerm_linux_virtual_machine.ws` | `size = var.vm_size` (`Standard_NV12ads_V710_v5`), `priority = "Spot"`, `eviction_policy = "Deallocate"`, `max_bid_price = -1`, `secure_boot_enabled = false`, `vtpm_enabled = false`, `disable_password_authentication = true`, `admin_ssh_key`, `os_disk` 1024 GiB Premium_LRS P30 (`caching = "None"`), `source_image_id` from the baseline gallery image (or pinned Canonical 26.04 `server` fallback), `custom_data = base64encode(templatefile(...))` | **`custom_data` changes force VM replacement** in Azure provider — intentional rebuild path (`reprovision`), while `ws.ps1 down`/`up` use deallocate/start to avoid Terraform replacement. |
| `azurerm_virtual_machine_data_disk_attachment.home` | `managed_disk_id = azurerm_managed_disk.home.id`, `virtual_machine_id = azurerm_linux_virtual_machine.ws.id`, `lun = 0`, `caching = "None"`, **saved-plan no-delete guard** | Survives VM deletion/replacement. Cloud-init mounts it only *after* attachment completes. |

**Terraform `depends_on` ordering detail:** `azurerm_linux_virtual_machine.vm` must reference or `depends_on` `azurerm_network_interface_security_group_association.nsga` only if you require NSG rules active before VM boots (optional). The `/home` attachment depends on both VM and disk. Cloud-init runs asynchronously after VM reaches provisioning state `Succeeded` — therefore `ws.ps1 up` and `Connect-CloudWorkstation` **poll SSH + a bootstrap readiness sentinel** (`/var/lib/ws/bootstrap-complete`) rather than assuming SSH availability means KDE/Sunshine are ready.

---

## 3. Provisioning and Re-provisioning Data Flow

### 3.1 First deployment (`ws.ps1 up` on empty subscription)

1. **Local preflight** (`Test-WsPrerequisites` — pure/read-only PowerShell function, unit-testable):
   - `az account show` succeeds; `az account get-access-token` not needed (az handles auth); subscription matches `-SubscriptionId` if supplied.
   - Quota check for `westus3` (both family vCPU quota for `NVadsA10` and regional Spot vCPU quota). Warn or fail early with exact portal link if available quota < required vCPUs (12 for `NV12ads`).
   - SSH public key file exists at `~/.ssh/az-cloud-ws_ed25519.pub` (offer to generate with `ssh-keygen` via guided command — CLI never overwrites an existing key).
   - `terraform` and `pwsh` present on local machine.
   - Operator CIDR computed (`Invoke-RestMethod -Uri https://api.ipify.org` fallback manual entry, normalized to `/32` IPv4) or explicit `-AllowedCidr`.
2. **Terraform apply**: creates RG, network, NSG, public IP, NIC, `/home` managed disk, Spot VM (`custom_data` rendered from `infra/cloud-init/cloud-config.yaml.tftpl`), and `/home` attachment. Terraform writes state locally and outputs public IP, private IP, VM name, disk ID.
3. **Cloud-init phases** on first boot (Ubuntu `cloud-init` executes `cloud_final_modules` before `cloud-init.target` finishes and before normal graphical session startup on first boot — SDDM is **not enabled** until bootstrap finishes to prevent login-before-mount):
   - Minimal shell pre-step downloads the pinned PowerShell **`7.7.1`** tarball (`powershell-7.7.1-linux-x64.tar.gz`, SHA-256 `a65a8c81e51dbc4d4f492c737b0a0c635444107748bfb470b04819932dde79eb`, 76,891,659 bytes), extracts it to `/opt/microsoft/powershell/7.7.1`, installs `libicu78` via `apt`, symlinks `/usr/bin/pwsh`, and invokes `pwsh -NoProfile -File` for all subsequent guest bootstrap scripts.
   - Runs `Initialize-HomeDisk.ps1` (§4 of design doc) → formats only if `blkid` empty, copies root `/home` skeleton, adds fstab UUID entry, mounts `/home`, verifies `findmnt`.
   - Runs `Install-GridDriver.ps1`:
     - Asserts Secure Boot off (`mokutil --sb-state` contains `SecureBoot disabled` or EFI var `SecureBoot` byte `00`).
     - Installs `build-essential`, `dkms`, `linux-headers-$(uname -r)`, `curl`, `ca-certificates`, `libgl1`, `mokutil`.
     - Downloads pinned GRID `.run` to `/var/cache/ws/`, verifies size + SHA-256, runs `--silent --dkms`, installs `linux-headers-azure` meta so future `-azure` kernels keep matching headers.
     - Sets kernel parameter `nvidia-drm.modeset=1` (plus EDID parameters if `hdr_mode` / `connector_name` supplied) in `/etc/default/grub`, runs `update-grub` and `update-initramfs -u`.
   - Runs `Install-DesktopStack.ps1`:
     - Installs KDE Plasma Wayland packages, `sddm`, `kscreen`, fonts (`fonts-noto`, `fonts-dejavu` for clean UI), `kde-cli-tools`.
     - Installs pinned Sunshine `.deb` after SHA-256 verification; ensures `getcap` on binary or applies `setcap cap_sys_admin+p` for KMS; adds user to `input,video,render` groups; installs `/etc/udev/rules.d/` permission rules for `/dev/uinput` if package rules absent.
     - Writes `~/.config/sunshine/sunshine.conf` (§5.3 of design doc) with non-secret settings; creates no credentials (Sunshine prompts account creation on first web visit).
     - Writes `/etc/sddm.conf.d/10-ws-autologin.conf` pointing to `plasma.desktop`.
     - Writes user KDE autostart `ws-display-init.desktop` running `ws-apply-display-mode.ps1` (uses resolved `connector_name`, mode `WxH@fps`, `hdr.enable`/`hdr.disable`, `wcg.enable`).
     - Configures `loginctl enable-linger`, enables Sunshine user service via `machinectl shell` or `sudo -u ... XDG_RUNTIME_DIR=/run/user/$(id -u ...)` with `systemctl --user enable`, masks screen lock / DPMS in `~/.config` on `/home`.
     - Enables `sddm.service` (now safe because `/home` is mounted), writes `/var/lib/ws/bootstrap-complete` JSON (timestamp, driver version, disk UUID, `hdr_mode`, git SHA of config), triggers one controlled reboot (`systemctl reboot` via cloud-init `power_state` or end of script).
4. **Post-boot health verification** (CLI `Wait-WsReady`):
   - Poll SSH (key-only) until reachable after reboot.
   - Remote checks over SSH: `/var/lib/ws/bootstrap-complete` exists; `nvidia-smi` succeeds; `findmnt /home` source UUID matches disk UUID; `systemctl is-active sddm` active; user session `loginctl show-session` `Type=wayland` and `Active=yes`; Sunshine process listening (`ss -ltn` includes 47990/47984/47989 locally).

### 3.2 Steady-state lifecycle state machine

```mermaid
stateDiagram-v2
    [*] --> Absent
    Absent --> Provisioning: ws.ps1 up (terraform apply)
    Provisioning --> Ready: cloud-init complete + post-boot health green
    Provisioning --> Failed: sentinel home-error / health timeout
    Failed --> Ready: ws.ps1 repair (re-run bootstrap over SSH)
    Ready --> Stopped: ws.ps1 down (az vm deallocate)
    Stopped --> Ready: ws.ps1 up (az vm start + bounded capacity retry)
    Stopped --> Ready: same-region SKU fallback (-replace VM, keep /home)
    Ready --> Replacing: ws.ps1 reprovision (terraform apply -replace VM)
    Replacing --> Ready: cloud-init mounts existing /home (never reformats)
    Stopped --> Replacing: ws.ps1 reprovision
    Replacing --> StoppedEvicted: Spot eviction (Delete policy only)
    Ready --> StoppedEvicted: Spot capacity eviction (Deallocate policy)
    StoppedEvicted --> Ready: ws.ps1 up (start or SKU fallback)
```

### 3.3 What `reprovision` does vs `up`/`down`

| Operation | Mechanism | VM resource | OS disk | `/home` disk | Local temp | Typical time |
|---|---|---|---|---|---|---|
| `up` (deallocated) | `az vm start` (or `terraform apply` if absent) | Kept | Kept (all OS packages intact) | Kept & mounted | Wiped by deallocate | ~1–2 min |
| `down` | `az vm deallocate` | Kept in Stopped-Deallocated | Kept | Kept | Wiped | ~1 min |
| `reprovision` | `terraform apply -replace=azurerm_linux_virtual_machine.vm` (CLI refuses un-scoped `destroy`) | Destroyed & recreated | Recreated from image + cloud-init | **Untouched**, detached during VM destroy and reattached | Fresh | ~10–15 min (cloud-init) or ~2–4 min (Phase 4 image) |

**Important Azure attachment caveat during replacement:** Azure detaches a data disk when a VM is deleted. The independent persistent `/home` disk is not deleted with the VM; `azurerm` 4.81.0 has no `delete_on_termination` attachment argument. Terraform's `azurerm_virtual_machine_data_disk_attachment` handles detach/reattach in dependency order because `vm` is replaced before `attachment` re-links (Terraform graph sees `virtual_machine_id` referencing replaced `vm.id`, so attachment resource is replaced in order after VM creation — verify in Phase 1 `terraform plan` review that plan shows replacement of `attachment` alongside `vm` and **no action on `azurerm_managed_disk.home`**). CLI gate in `Reset-CloudWorkstation`: runs `terraform plan` first, parses JSON (`-out` plan + `terraform show -json`) and **hard-aborts** if the plan contains a `delete` action for `azurerm_managed_disk.home`. This is an executable safety gate on top of `prevent_destroy`.

---

## 4. Session, Display, and Encoding Process Architecture

### 4.1 Processes on the VM

```
systemd (PID 1)
├── sddm.service (display-manager.service alias)          [enabled after /home verified]
│   └── Xorg/weston? No — SDDM starts Wayland greeter/session via systemd-logind seat0
│       └── user systemd session: plasma-workspace-wayland.target
│           └── kwin_wayland --drm                         [owns DRM master on /dev/dri/card*]
│               ├── Plasma shell, KWin compositor (HDR enabled on output via kscreen-doctor)
│               └── KDE autostart: ws-display-init.desktop
│                   └── ws-apply-display-mode.ps1          [kscreen-doctor mode + hdr + wcg]
├── user@<uid>.service (lingering enabled)
│   └── app-dev.lizardbyte.app.Sunshine.service            [systemd --user unit, alias sunshine.service]
│       └── sunshine                                       [capture=kms (cap_sys_admin) or capture=kwin; encoder=nvenc]
└── ws-preempt.timer (optional)                            [polls IMDS Scheduled Events for Preempt]
```

### 4.2 DRM/KMS and capture interaction — two capture paths

Sunshine supports two Linux capture paths relevant to KDE Plasma Wayland (`capture` values from official config docs):

- **`capture = kms` (primary target for true HDR10)**:
  - Captures directly from DRM/KMS at kernel level — grabs framebuffer format including 10-bit PQ scanout when KWin sets HDR output metadata.
  - Requires `CAP_SYS_ADMIN` capability on the `sunshine` binary (`setcap` step) and Sunshine running while the target connector is active (not disabled or DPMS-off).
  - Does **not** rely on XDG portal permission dialogs — essential for unattended autologin.
  - `output_name` set to the exact connector name printed in Sunshine startup log (`Info: Detected display: <name> (id: ...)`).
- **`capture = kwin` (Plasma-native fallback)**:
  - Uses KDE's screencasting interface directly inside the logged-in KWin session (official Sunshine `kwin` capture choice). Runs in user session — no `cap_sys_admin` needed, no sandbox (we install native `.deb`).
  - Good SDR fallback and useful diagnostic if KMS framebuffer format conversion misbehaves on vGPU. Phase 0 records whether `kwin` capture supports 10-bit/HDR on GRID or is limited to SDR/8-bit — we do not assume HDR through `kwin`.

**Sunshine capability & group prerequisites (verified from Sunshine docs):**
- KMS capture: `cap_sys_admin` on the resolved Sunshine binary path (`readlink -f $(command -v sunshine)` — note Debian/Ubuntu package may place binary at `/usr/bin/sunshine` or `/usr/lib/sunshine/sunshine` — always resolve symlink with `readlink -f` before `setcap`).
- Virtual keyboard/mouse input: `/dev/uinput` read/write access for Sunshine's user (`input` group + udev rule from package). Group changes require a **new login session** — since SDDM autologin starts after bootstrap's final reboot, groups take effect naturally.

### 4.3 HDR state and KWin behavior

- `ws-apply-display-mode.ps1` runs `kscreen-doctor` **with one atomic invocation** (kscreen-doctor help explicitly recommends putting all options into one command because they apply atomically):
  - HDR mode: `kscreen-doctor output.<conn>.mode.<W>x<H>@<fps> output.<conn>.hdr.enable output.<conn>.wcg.enable`
  - SDR mode: `kscreen-doctor output.<conn>.mode.<W>x<H>@<fps> output.<conn>.hdr.disable` (and optional `.wcg.disable` — leave WCG enabled if desired; HDR off suffices).
  - Verifies exit code and re-queries `kscreen-doctor -o` to log `HDR: enabled` vs `disabled`.
- `output_name` / `<conn>` discovery logic:
  - If configured `connector_name` non-empty, use it.
  - Otherwise pick first connected output reported by `kscreen-doctor -o` (preferring an output with `Modes` containing target resolution).
- If client disconnects (`Ctrl+Alt+Shift+Q`), Sunshine stops encoding and the VM simply sits at the unlocked KDE desktop. Because there is no physical monitor to burn in on the VM side and screen lock/DPMS are disabled, leaving the session logged in is intended.

### 4.4 Client decode pipeline on Debian 13 (RX 6700 XT + Quadro P400)

Moonlight Qt uses hardware decode where available:
- AMD RX 6700 XT (Navi 22) supports **HEVC Main10 hardware decode** via VAAPI (`VAProfileHEVCMain10` / `VAEntrypointVLD`) and Vulkan Video on Mesa 25.0.7. It does not need AV1 (AV1 not used on A10 anyway).
- The client is a **native source build** (`~/.local/bin/moonlight`, built from pinned tag `v6.2.0` commit `de2467e433821664cdd2224aad8c89a625be1ad9` against system Qt 6 Wayland). It runs directly on the host with no sandbox and loads system Qt Wayland (`libqwayland.so`). Because the machine also has a **Quadro P400** (`0000:b3:00.0`), the process can see both GPUs; client launch environment pins AMD and strict Wayland:
  - `LIBVA_DRIVER_NAME=radeonsi` (forces Mesa AMD VAAPI driver rather than probing NVIDIA/nouveau).
  - `MESA_VK_DEVICE_SELECT=1002:73df` (if Moonlight's renderer uses Vulkan, forces physical device vendor/device ID `1002:73df` — RX 6700 XT).
  - `QT_QPA_PLATFORM=wayland` (ensures Moonlight window runs natively on Wayland, not XWayland — important for KWin HDR output path).
- **Local HDR must already be enabled before Moonlight connects**: known Moonlight Qt issue ([#1577](https://github.com/moonlight-stream/moonlight-qt/issues/1577)) reports that on KDE Wayland, Moonlight's HDR setting does not automatically switch the local monitor into HDR mode. On this operator's machine, HDR is already enabled on both `DP-2` and `DP-3`, so requirement is satisfied; setup guide still includes explicit verification via `kscreen-doctor -o`.

---

### 4.5 GCP Hermes probe: verified display path and remaining capture issue

The 2026-12-24 GCP probe reached the following working process architecture:

- One system-level `az-cloud-ws-hermes.service` owns listeners 47984, 47989, 47990, and 48010. The user-level duplicate is disabled.
- The unit supplies `QT_QPA_PLATFORM=wayland`, `XDG_CURRENT_DESKTOP=KDE`, and `XDG_SESSION_DESKTOP=KDE`, allowing Hermes to detect KWin and use `kscreen-doctor` successfully.
- Hermes creates `Virtual-1` at 3840×2160@60 and enables HDR/WCG. Moonlight connects to the forced `Desktop` virtual display after the paired device is granted Direct Internet access.
- `hermes-kms-compositor` 0.5.0-1 is installed and `libhermes-kms-gpu-pair.so` is mapped into the KWin process launched through `hermes-kms-kwin --session`.

Measured results:

- 3840×2160@60 HEVC Main10 SDR worked initially. The later virtual-display stream negotiated 10-bit HDR with Rec.2020 + SMPTE ST 2084 PQ and showed a usable KDE desktop.
- Client measurements showed about 43 ms network latency and 0% drops. Verified stream logs had no DMA-BUF/OpenGL import errors.
- The capture remained **AR24 CPU copy**, with a measured slow path of about 13.5 FPS and 40 ms host processing per frame. The GPU-pairing preload did not activate a 10-bit scanout on KWin 6.6.7. KWin also logged a `/dev/dri/renderD128` permission failure that needs investigation during the next controlled session.

The production capture gate therefore remains open. Before implementing the durable module, prove an **AR30/AB30/XR30** framebuffer and sustained 60 FPS with a usable desktop. The official compositor package verified for the probe has SHA-256 `ed43645f69e192606c25be0f11b003bc80a6c8c8d13534756a47037df5c0e399`; do not treat its installation as proof of GPU pairing.

### 4.6 Punktfunk probe: working HDR game branch, SDR desktop branch

The 2026-12-25 follow-up installed Punktfunk 0.49.0 and patched gamescope `3.17.0.pfhdr45-1` beside the disabled Hermes service. Its verified game-path process architecture is:

`Moonlight → Punktfunk GameStream → host-spawned headless punktfunk-gamescope → PipeWire P010 BT.2020/PQ DMA-BUF → NVENC HEVC Main10`

- The `vkcube (test)` game session sustained 60.006 host FPS in a 30-second recording with zero dropped/repeated frames. Moonlight reported 60.00 decode FPS and 59.96 render FPS over 4 minutes 50 seconds, with 0.00% network drops and 73 ms average network latency.
- The KWin `Desktop` branch instead created an 8-bit BGRx virtual output and negotiated SDR. Punktfunk's documented architecture requires gamescope for this Linux HDR path, so game success does not satisfy the usable-HDR-desktop gate.
- The capture format was planar P010 rather than packed AR30/AB30/XR30. The host used zero-copy DMA-BUF with no CPU capture fallback.
- Moonlight's old Sunshine UUID caused pre-pairing rejection. An isolated portable profile established a fresh identity, and `punktfunk-host ctl pin` completed pairing without exposing console credentials.

### 4.7 Hermes SDR fallback: rejected on performance and capture architecture

The 2560×2160@60 SDR test confirmed that disabling HDR does not change the underlying capture path. Hermes selected **AR24 CPU-copy**, while Moonlight measured **13.56 incoming/decode/render FPS** over 2 minutes 13 seconds. Average host processing was 22.4 ms; network and jitter loss were both 0.00%, isolating the failure to the host path.

This configuration fails the owner's hard requirement for GPU rendering/capture and is unusable at 13–18 FPS. SDR-only deployment is not an acceptable fallback for the current Hermes/NVIDIA L4 path.

### 4.8 AMD V710 / Hermes: zero-copy capture, rejected on frame rate

The eastus AMD V710 probe paired and streamed 2560×2160@60 SDR after removing the cloud-image `blacklist amdgpu` entry, installing firmware, enabling `hermes_kms_plasma_gpu_pairing`, forcing the Desktop virtual display, and correcting the seatd unit to use `/usr/sbin/seatd`. Host logs selected `HERMES-1` with zero-copy DMA-BUF capture and `hevc_vaapi`; the encoded stream was 8-bit HEVC Main/NV12.

The 2-minute-28-second client summary measured **13.56 incoming/decode/render FPS**, 5.9 ms host processing, 0.66 ms decode, 0.00% network/jitter loss, and 68 ms average network latency. The owner observed mostly about 12 FPS with brief 30–48 FPS bursts. This fails the sustained-60-FPS requirement, with the remaining bottleneck in host-side frame delivery rather than network transport or local decode; its exact mechanism is unproven. The VM was deallocated and had no persistent `/home` disk.

A follow-up renderer-only probe verified KWin hardware composition: only connected `Virtual-1` remained as primary, Wayland EGL reported **AMD Radeon PRO V710**, and a KWin restart produced no software-fallback messages. The working configuration uses `initial_enabled=1`, a udev `/dev/amd-v710-render` alias, `KWIN_RENDER_NODES=/dev/amd-v710-render`, and `KWIN_DRM_DEVICES=/dev/amd-v710-render:/dev/dri/by-path/platform-hermes-kms.0-card`. Hermes was masked for the check, then unmasked and left enabled but inactive.

The subsequent SDR stream measured **59.71 incoming/decode FPS and 59.70 render FPS** with 0.00% network loss. HEVC Main10 HDR measured **59.69 incoming/decode FPS and 59.60 render FPS**, with 0.00% network loss and 0.14% jitter loss. Live HDR overlay showed **60.36 FPS**. These results pass the production display gate; `docs/superpowers/specs/2026-12-25-amd-v710-production-design.md` is the approved production specification.

## 5. Port and Packet Flow

| Connection | Initiator → Target | Ports | Transport/encryption |
|---|---|---|---|
| SSH management | Operator IP → Public IP (NSG allowlist) | TCP 22 | OpenSSH encrypted; key-only auth |
| Sunshine pairing Web UI | Operator browser `https://127.0.0.1:47990` → SSH tunnel → VM `127.0.0.1:47990` | Inside tunnel: TCP 22 external; loopback 47990 internal | SSH tunnel encryption over TLS/self-signed local UI |
| Moonlight discovery/control/pairing | Moonlight client → Public IP | TCP 47984, 47989, 48010 | Sunshine HTTPS/TLS + paired client certificates |
| Moonlight video/audio/input stream | Moonlight client ↔ Public IP | UDP 47998, 47999, 48000, 48002, 48010 (+ TCP 47989 fallback/control) | SRTP / Sunshine encryption negotiated with paired cert |
| VM → internet (apt, GitHub, drivers) | VM → Internet | Outbound TCP 443/80, UDP 123 | Standard egress; NSG default outbound allow |

---

## 6. Configuration and Secrets Model

| Configuration class | Storage | Persistence | Example |
|---|---|---|---|
| Non-secret stack settings | `config/workstation.defaults.json` + `local.auto.tfvars` (gitignored for operator values) | In project folder on local machine | `vm_size`, `location`, `eviction_policy`, `hdr_mode`, `bitrate`, `allowed_source_cidrs` |
| Terraform state | `infra/terraform/terraform.tfstate` (local backend; `.gitignore`d) | Local machine | Azure resource IDs, rendered `custom_data` hash |
| Guest bootstrap sentinel | `/var/lib/ws/bootstrap-complete.json` on OS disk | Survives deallocate, lost on `reprovision` (recreated) | Mount UUID, driver version, config hash |
| Sunshine admin user/password | Created interactively on first visit to Web UI, stored hashed in Sunshine config dir (`~/.config/sunshine/sunshine_state.json`) | **On `/home`** → survives `reprovision`! | Operator-chosen password (never in cloud-init) |
| Moonlight pairing certificates | Sunshine `~/.config/sunshine/` on `/home` + Moonlight config dir on local machine (`~/.config/Moonlight Game Streaming Project/`) | **On `/home`** → pairing **survives `reprovision`**! | Paired client public certs |
| SSH host keys | `/etc/ssh/` on OS disk | Lost on `reprovision` (expected — client `StrictHostKeyChecking=accept-new` or `known_hosts` cleanup documented for VM public IP) | Generated per fresh VM |
| User dev credentials (`gh`, git keys) | Operator-created in `/home/<user>` after login | Survive `reprovision` | Documented in setup guide |

**Notable benefit of putting Sunshine config on `/home`:** Sunshine's default config directory is `~/.config/sunshine` for the user running it (confirmed in official config doc). Since Sunshine runs as `<admin_username>`'s systemd user service and `<admin_username>`'s home is on `/home`, Sunshine's admin password hash and paired client certificates **automatically survive VM reprovisioning** — the operator pairs once and re-pairing after rebuild is unnecessary. (Caveat: Sunshine may bind or display by machine name/IP; pairing metadata keyed by client cert survives — Phase 1 verifies pairing survives a `Reset-CloudWorkstation` run.)

---

## 7. Failure Modes and Diagnostics

| Symptom | Root cause candidate | Diagnostic command (over SSH) | Fix |
|---|---|---|---|
| `up` fails with `SkuNotAvailable` / `AllocationFailed` | Spot capacity exhausted in that region/SKU | `az vm list-skus -l westus3 --size Standard_NV12ads_A10_v5` + retry output | `up` retries → SKU fallback ladder (`NV6ads`, `NV18ads`) in `westus3`; manual snapshot fallback to `westus2` |
| VM boots to SSH, black screen / Moonlight error connecting | SDDM started on non-GPU connector or `/home` not mounted | `findmnt /home`; `loginctl list-sessions`; `cat /var/lib/ws/bootstrap-home-error` | Mount `/home`, restart `sddm`; run `ws-apply-display-mode.ps1` |
| `kscreen-doctor ... hdr.enable` returns error / `applying config failed` | Forced connector not HDMI or EDID lacks required blocks | `kscreen-doctor -o`; check `edid-decode` output for `c45d37` / HDR Static Metadata; `cat /sys/kernel/cmdline` | Switch connector to `HDMI-A-1` with real HDMI EDID; if still rejected on GRID slice → `Sdr10Bit` mode |
| Sunshine streams but log shows `Color coding: SDR` | Host HDR disabled at stream start, or client requested SDR | `journalctl --user -u app-dev.lizardbyte.app.Sunshine --since -5m` (or `~/.config/sunshine/sunshine.log`); check client HDR checkbox | Enable host HDR (`kscreen-doctor`), enable HDR in Moonlight, ensure local monitor HDR enabled |
| Moonlight "HEVC Main10 / HDR not supported" grayed out | Client running on XCB/XWayland or wrong GPU VAAPI driver | Launch with `QT_DEBUG_PLUGINS=1` and confirm `libqwayland.so` loaded; check `QT_QPA_PLATFORM=wayland LIBVA_DRIVER_NAME=radeonsi`; `vainfo --display drm --device /dev/dri/renderD128` | Relaunch native client with `QT_QPA_PLATFORM=wayland LIBVA_DRIVER_NAME=radeonsi MESA_VK_DEVICE_SELECT=1002:73df`; restart local KDE Wayland session if needed |
| Video lags / CPU spikes on VM | Sunshine fell back to software encoder or AV1 | Sunshine log `Creating encoder` line — must be `hevc_nvenc`, not `libx265`/`libx264` software | Keep `encoder = nvenc`, `av1_mode = 1`, `hevc_mode = 3`; check GPU driver loaded with `nvidia-smi` |
| Stream stutters at fixed interval | HDR/VSync/capture mismatch or VM on shared Wi-Fi | Moonlight `Ctrl+Alt+Shift+S` stats (`network` latency, dropped frames); `kms_vblank_capture` option | Use wired Ethernet to router on local machine if Wi-Fi jitter; test `kms_vblank_capture = enabled` (opt-in KMS pacing) |
| Rebuilt VM warns "REMOTE HOST IDENTIFICATION HAS CHANGED" | Fresh OS disk has new SSH host keys on same static public IP | SSH warning shows fingerprint | Remove stale host key line (`ssh-keygen -R <public-ip>`) — document safe verification against Terraform-fetched fingerprint rather than blind disabling |
| `ws.ps1 reprovision` fails plan check on `home` disk | Misconfigured variable/disk name mismatch in plan | `terraform show -json` inspected by CLI | Hard-stop before apply — never bypass `prevent_destroy` or force `-destroy` |

---

## 8. Cost Allocation Tags and Observability

All Terraform resources get tags: `Project = "az-cloud-ws"`, `Owner = "<operator>"`, `ManagedBy = "terraform"`, `Environment = "dev"`. These tags feed an Azure Cost Analysis view filtered on `Project = az-cloud-ws` so compute, storage, public IP, and Bandwidth egress can be checked against the credit balance each week. `ws.ps1 status` prints VM `powerState`, current spot SKU price context (optional price API query cached locally), `/home` disk size/SKU, and Sunshine reachability — avoiding surprise credit burn from a forgotten running VM.
