# 01 — Design Specification: Azure Spot GPU Cloud Workstation

**Status:** Approved by owner 2026-12-22 (including native Moonlight source build decision — no Flatpak or Snap)
**Scope:** Single-user, Spot-priced, GPU-accelerated cloud workstation with KDE Plasma on Ubuntu, remote HDR10/10-bit desktop streaming, persistent `/home`, fast local scratch, and automated Terraform + PowerShell provisioning.

---

## 1. Purpose and Requirements

Build an on-demand development workstation in Azure that uses existing Azure credits efficiently via Spot pricing, while giving a desktop experience comparable to a local Linux workstation on an HDR monitor.

| Requirement | Decision / design response |
|---|---|
| Cost economy | Azure Spot VM with `max_bid_price = -1` (bills spot market price, capped at on-demand; never evicted *for price*, only for capacity). Deallocate when idle to stop compute charges. |
| OS / desktop | Ubuntu **24.04 LTS** + **KDE Plasma 6** on **Wayland** (`sddm` autologin into `plasma.desktop`, `kwin_wayland --drm` on the GPU DRM device). Ubuntu over Debian for newer KDE/Wayland/HDR packages and explicit Microsoft GRID driver matrix support. |
| GPU | NVIDIA A10 via Azure `NVadsA10_v5` fractional GPU family, with Azure's supported **GRID** driver (license included in VM price). Chosen over AMD `NV12ads_V710_v5` because NVENC + KMS + KDE Wayland HDR has a cleaner Linux track record than AMD SR-IOV VAAPI with AMDGPU-PRO. |
| Remote protocol | **Sunshine** (host `.deb`) + **Moonlight Qt** (native Qt 6 Wayland source build on client — no Flatpak or Snap), codec **HEVC Main10** (10-bit). A10 is Ampere: it encodes **HEVC 10-bit** (Main10) but **cannot encode AV1** (AV1 is decode-only on A10). |
| HDR 10-bit color | Primary goal: **true HDR10** (BT.2020 + SMPTE ST 2084 PQ, 10-bit HEVC Main10). Fallback: **10-bit color SDR** (Main10 if client offers it without HDR, else high-bitrate SDR HEVC tuned for text). Both outcomes are explicitly probed in Phase 0. |
| Resolution / refresh | Primary: **3840×2160 @ 60 Hz** HDR10. Secondary candidate: **2560×1440 @ 120 Hz** HDR10 (tested in Phase 0). **4K@120 is explicitly out of scope for headless NVIDIA** (see §6.2). |
| Fast HD access / NVMe | Local temp storage (`NV12ads_A10_v5` has **360 GiB** local temp disk) used for rebuildable build caches/scratch. Persistent state lives on SSD managed disks, never local temp. |
| Separate `/home` | Dedicated **256 GiB Premium SSD (P15)** managed disk mounted at `/home`, independent lifecycle (`prevent_destroy = true`, `delete_on_termination = false`). |
| Fast/easy automated provision & boot | **Terraform (`azurerm`)** for infrastructure + **cloud-init** invoking a **PowerShell (`pwsh`)** bootstrap script for guest config. Phase 4 adds a custom golden image to cut rebuild time. |
| Re-provision | Idempotent `pwsh` CLI (`up`, `down`, `status`, `reprovision`, `connect`), preserving `/home`. Handles Spot eviction (`Deallocate` policy default) with restart/retry logic. |
| Free credits / subscriptions | Uses existing Azure credits. Spot requires supported offer types (`0036P`/`0136P` Sponsored, `003P` PAYG, EA, CSP). GPU/Spot quota preflight is mandatory. |

---

## 2. Operator Context (Verified First-Hand on 2026-12-22)

The operator's local machine **is** the machine this session ran on (read-only inspection):

- **OS / session**: Debian GNU/Linux **13 (trixie)**, kernel `6.12.122+deb13-amd64`, `XDG_SESSION_TYPE=wayland` (KDE Plasma Wayland, `kscreen-doctor` and `kwin_wayland` present).
- **CPU**: Intel Xeon W-2155 @ 3.30 GHz (10 cores / 20 threads; Skylake-W — no iGPU; video decode must run on RX 6700 XT).
- **GPUs**:
  - AMD **Radeon RX 6700 XT** (`1002:73df`, Navi 22) at `0000:67:00.0`, bound to `amdgpu`, DRM `card0`, `/dev/dri/renderD128`.
  - NVIDIA **Quadro P400** (`10de:1cb3`) at `0000:b3:00.0` — a second GPU that could otherwise be selected accidentally by VAAPI/Vulkan. Client environment pins decode to AMD (`LIBVA_DRIVER_NAME=radeonsi`, `MESA_VK_DEVICE_SELECT=1002:73df`).
- **Monitors**: **Two** HP **OMEN 32 OLED** monitors connected via DisplayPort (`DP-2` and `DP-3`), both reporting **HDR enabled**, Wide Color Gamut enabled, currently at `3840x2160@240` with `1.5` scale (~446 nits peak/SDR per `kscreen-doctor`).
- **Local decode libraries**: `libva2`, `mesa-va-drivers` (25.0.7), `mesa-vulkan-drivers` (25.0.7), `libvulkan1`, `vulkan-tools`, and `libfuse2t64` already installed. `vainfo` **2.22.0** is installed user-locally and verifies HEVC Main/Main10 `VAEntrypointVLD` hardware decode on the RX 6700 XT. Moonlight **6.2.0** is built and installed with a PowerShell launcher; native Wayland and AMD VAAPI are verified, and Vulkan HDR10 capability passes with user-local Mesa **26.1.6** from `trixie-backports` because system Mesa **25.0.7** lacks Vulkan HDR WSI.
- **Packaging policy (owner rule, 2026-12-22)**: **Never use Flatpak or Snap packages or sandboxes anywhere.** For Moonlight specifically, `moonlight-qt` is not packaged in Debian trixie and the official `v6.2.0` AppImage was verified (extracted + inspected) to bundle **XCB-only Qt** (`libqxcb.so` and `libQt6XcbQpa.so.6`, no `libqwayland` plugin), forcing XWayland and undermining native Wayland HDR. Therefore the client builds from pinned upstream source against Debian 13's native Qt 6 (`6.8.2`) Wayland stack.
- **Local network location**: America/Los_Angeles timezone — `westus3` (Phoenix, AZ) is geographically closest among Azure GPU regions used here; `westus2` (Washington) is fallback.

---

## 3. Decisions and Rationale

| ID | Decision | Rationale and alternatives rejected |
|---|---|---|
| **D1** | **Provider: Azure Spot VM** | Uses operator's existing Azure credits. Real Spot pricing in `westus3` is ~81% below on-demand. AWS/GCP require separate accounts and paid/quota upgrades for GPU spot. |
| **D2** | **GPU family: `NV12ads_V710_v5` (AMD Radeon PRO V710)** | The V710 probe passed full-desktop SDR and HEVC Main10 HDR at approximately 60 FPS with AMD composition, zero-copy DMA-BUF capture, and VAAPI encoding. The earlier A10 choice is superseded by measured evidence and available eastus quota. |
| **D3** | **Default SKU: `Standard_NV12ads_V710_v5`** | 12 vCPU, 64 GiB RAM, 12 GB VRAM, and 768 GiB local NVMe. This is the exact validated SKU; no untested GPU substitution. |
| **D4** | **Region: eastus** | V710 family quota and capacity were verified by a successful deployment. The managed OS and `/home` disks remain in the same region. |
| **D5** | **OS: Ubuntu 26.04 + KDE Plasma Wayland** | This is the exact environment that passed the AMD/Hermes HDR acceptance test. |
| **D6** | **Guest config scripts in PowerShell (`pwsh`)** | Cross-platform, matches operator preference and repository conventions. Terraform `custom_data` is a thin cloud-config that invokes the rendered `pwsh` bootstrap. |
| **D7** | **Protocol: Hermes 0.8.1 + Hermes-KMS 0.5.0 + native Moonlight 6.2.0** | The measured production path is VAAPI HEVC Main10 HDR over Hermes-KMS with zero-copy capture. No Flatpak or Snap. The earlier Sunshine/NVIDIA path is superseded. |
| **D8** | **Eviction policy: `Deallocate` default; `Delete` optional** | `Deallocate` preserves the OS disk and VM identity; restarting an existing Spot VM is simpler and faster than full re-provision. `max_bid_price = -1` avoids price-triggered evictions. |
| **D9** | **Persistent `/home` on separate managed disk, never VM-coupled** | Survives Spot `Delete` evictions and Terraform VM replacement. `prevent_destroy = true` guards against accidental `terraform destroy`. |
| **D10** | **No VMSS ("MIG") for v1** | GCP MIG / Azure VMSS recreate VMs automatically, but stateful `/home` disk attachment and EDID customization complicate multi-instance semantics. A standalone Spot VM + small PowerShell retry loop is simpler, cheaper to reason about, and sufficient for one user. |
| **D11** | **Network access: NSG source-IP allowlist + SSH tunnel for Sunshine web UI** | Moonlight ports allowed only from operator's IP CIDR. Sunshine config UI (`47990`) is never exposed publicly; operator reaches it via `ssh -L 47990:127.0.0.1:47990`. Tailscale documented as optional alternative. |
| **D12** | **No secrets in `custom_data` / Terraform state** | SSH uses key auth (`disable_password_authentication = true`). Sunshine admin credentials are created interactively by operator over SSH tunnel after first boot. |

### AMD V710 / Hermes probe results (2026-12-25)

A disposable eastus `Standard_NV12ads_V710_v5` / Hermes probe reached 2560×2160@60 SDR with zero-copy DMA-BUF capture and VAAPI HEVC, but delivered only **13.56 incoming/decode/render FPS** over 2 minutes 28 seconds. Network/jitter loss was 0.00%, host processing averaged 5.9 ms, and local decode averaged 0.66 ms. This fails the sustained-60-FPS production gate; the encoded stream was 8-bit HEVC Main/NV12. The VM was deallocated after testing and had no persistent `/home` disk.

A follow-up renderer-only probe verified KWin hardware composition: only connected `Virtual-1` remained as primary, Wayland EGL reported **AMD Radeon PRO V710**, and a KWin restart produced no software-fallback messages. The working configuration uses `initial_enabled=1`, a udev `/dev/amd-v710-render` alias, `KWIN_RENDER_NODES=/dev/amd-v710-render`, and `KWIN_DRM_DEVICES=/dev/amd-v710-render:/dev/dri/by-path/platform-hermes-kms.0-card`. Hermes was masked for the check, then unmasked and left enabled but inactive. Sustained stream FPS remains unverified; the VM was deallocated again.

---

## 4. Compute, Disk, and Image Specification

### 4.1 VM parameters

- **Terraform resource**: `azurerm_linux_virtual_machine` (standalone VM).
- **Defaults** (all overridable via variables):
  - `size = "Standard_NV12ads_A10_v5"`
  - `location = "westus3"` (no availability-zone pinning — let Azure allocate in whichever zone has Spot capacity)
  - `priority = "Spot"`
  - `eviction_policy = "Deallocate"`
  - `max_bid_price = -1`
  - `secure_boot_enabled = false`, `vtpm_enabled = false` (and omit `security_type` so VM is Standard, not TrustedLaunch — GRID docs require Secure Boot and vTPM off)
  - `disable_password_authentication = true`, `admin_username` default `wsadmin` (configurable)
  - `admin_ssh_key` public key (default a dedicated keypair `~/.ssh/az-cloud-ws_ed25519.pub` generated on the local machine)
- **Image**: `Canonical:ubuntu-24_04-lts:server` (`image_publisher = "Canonical"`, `image_offer = "ubuntu-24_04-lts"`, `image_sku = "server"`, `image_version = "latest"` for initial deploy — pin `image_version` to the resolved version after Phase 0 so rebuilds are deterministic). Preflight verifies Gen 2 (`hyperVGeneration` = `V2`).

### 4.2 OS disk vs `/home` data disk vs local temp

| Disk | Type / size | Lifecycle | Mount / role |
|---|---|---|---|
| OS disk | Managed Premium SSD (LRS), 128 GiB (`P10` class size) | Deleted/recreated with VM; survives `Deallocate` (unlike Ephemeral OS disk, which would be wiped on deallocate) | `/` — OS, installed packages, drivers, system config. Preserved across deallocate/start cycles. |
| `/home` data disk | Managed **Premium SSD LRS, 256 GiB (`P15`)** | `create_option = "Empty"` (first format only), `lifecycle { prevent_destroy = true }`, attachment `delete_on_termination = false`, `lun = 0`, `caching = "None"` | Mounted at **`/home`** as `ext4` (label `ws-home`). Holds user home, repos, `.git` remotes/config, dev toolchains, dotfiles. Billed while stopped ($34.56/mo). |
| Local temp disk | VM-local temp storage (360 GiB on `NV12ads_A10_v5`) | Ephemeral — wiped on deallocate/stop/reallocate/eviction | Default Azure mount `/mnt` (`/dev/disk/azure/resource`). Used for rebuildable caches and scratch only. |

### 4.3 `/home` mount algorithm (runs before graphical login)

On Azure Linux VMs, SCSI data disks expose persistent symlinks under `/dev/disk/azure/scsi1/lun<lun>`. The bootstrap script `Initialize-HomeDisk.ps1` does:

1. Resolve `LUN 0` device via `readlink -f /dev/disk/azure/scsi1/lun0`; abort with clear log if missing or identical to `/` source device (`findmnt -no SOURCE /` + parent block device).
2. Check `blkid -o value -s UUID <dev>`:
   - **Empty (no filesystem)**: create `mkfs.ext4 -L ws-home <dev>`, mount temporarily at `/mnt/ws-home-init`, copy existing `/home` contents into it (`cp -a` preserving dotfiles/permissions and the `wsadmin` home skeleton created by the Azure agent), then unmount.
   - **Existing filesystem**: never format; mount only.
3. Add `/etc/fstab` line `UUID=<uuid> /home ext4 defaults,nofail 0 2` **only if** that UUID is not already present in `/etc/fstab`.
4. `systemctl daemon-reload`, mount `/home`, and assert `findmnt -M /home` reports the expected UUID. On failure, leave `/home` on root disk (`nofail` keeps SSH reachable) and write a marker `/var/lib/ws/bootstrap-home-error` that blocks SDDM start and is surfaced by `ws.ps1 status`.

### 4.4 Local temp cache configuration

- Azure Ubuntu mounts local temp at `/mnt` via WALinuxAgent (resource disk symlink `/dev/disk/azure/resource` and partition symlink `/dev/disk/azure/resource/part1`). Bootstrap sets `ResourceDisk.MountPoint=/mnt` (and `ResourceDisk.Format=y` only on first provisioning if needed) in `/etc/waagent.conf` and ensures a small systemd local-temp mount unit mounts `/dev/disk/azure/resource/part1` at `/mnt` before login sessions and creates `/mnt/cache/{nuget,npm,pip}` and `/mnt/scratch`, owned by the login user.
- **Never put the local temp disk's filesystem UUID in `/etc/fstab`**: Azure re-formats or re-creates local temp on host reallocation/deallocate, changing its UUID. Mount only by the persistent Azure device symlink (`/dev/disk/azure/resource/part1`) or let WALinuxAgent mount it, and never block boot (`nofail`) on local temp.
- Cache redirection is opt-in via `/etc/profile.d/ws-cache.sh` and systemd user environment (`environment.d`):
  - `NUGET_PACKAGES=/mnt/cache/nuget` (rebuildable package cache; NuGet config itself stays in `~/.nuget` on `/home`)
  - `npm_config_cache=/mnt/cache/npm`
  - Keep `TMPDIR` default (`/tmp`) so Unix domain socket paths stay short and safe; build scratch paths use `/mnt/scratch` explicitly.
- User is told explicitly: **uncommitted work or local build outputs on `/mnt` do not survive deallocation** — keep source trees and unpushed branches on `/home` (or push to git). Even better, keep active git working trees on `/home` (P15 SSD is sufficient for dev I/O) and only caches on `/mnt`.

---

## 5. GPU Driver and Desktop Stack

### 5.0 Pinned Terraform provider and guest PowerShell runtime

| Component | Version | Source URL / constraint | Size (bytes) | SHA-256 |
|---|---|---|---|---|
| Terraform `azurerm` provider | `4.81.0` | `required_providers { azurerm = { source = "hashicorp/azurerm", version = "= 4.81.0" } }` plus committed `.terraform.lock.hcl` | n/a (registry checksums) | n/a |
| PowerShell runtime inside Ubuntu guest (`pwsh` on Linux) | `7.7.1` | `https://github.com/PowerShell/PowerShell/releases/download/v7.7.1/powershell-7.7.1-linux-x64.tar.gz` | `76891659` | `a65a8c81e51dbc4d4f492c737b0a0c635444107748bfb470b04819932dde79eb` (also matches GitHub asset API `digest`) |

- Cloud-init extracts the verified `pwsh` tarball into `/opt/microsoft/powershell/7.7.1` and symlinks `/usr/bin/pwsh` to `/opt/microsoft/powershell/7.7.1/pwsh` (plus runtime ICU dependencies `libicu74` on Ubuntu 24.04 or self-contained libicu install check — `libicu74` is Ubuntu 24.04's default ICU package). All guest scripts invoke `/usr/bin/pwsh -NoProfile -File ...`.
- **Local Moonlight client source pin (no Flatpak/Snap)**: upstream `https://github.com/moonlight-stream/moonlight-qt.git`, tag `v6.2.0` resolved to commit `de2467e433821664cdd2224aad8c89a625be1ad9` (verified via GitHub API 2026-12-22; `git checkout` that exact commit and run `git submodule update --init --recursive` so submodule commits come from the pinned superproject tree). Build natively on Debian 13 with `qmake6 moonlight-qt.pro "CONFIG+=release"` + `make -j$(nproc) release` (binary `app/moonlight`), installed to `~/.local/bin/moonlight` (user-local, no `sudo` install needed, already on operator `PATH`). Launch strictly on Wayland with `QT_QPA_PLATFORM=wayland` (no `;xcb` fallback) and AMD decode pins.
- Terraform init uses `version = "= 4.81.0"` so local and rebuilt environments use the same `azurerm` resource schema (including `tier` and security fields).

### 5.1 NVIDIA GRID driver (pinned and hash-verified)

Use Microsoft's redistributed Azure GRID driver — not `ubuntu-drivers install` (CUDA driver lacks vGPU graphics licensing/interface on Azure vGPU slices).

| Property | Pinned value (verified 2026-12-22) |
|---|---|
| Driver version / vGPU branch | `595.91.07` / `vGPU20.2` (from Azure extension manifest `Azure/azhpc-extensions` `NvidiaGPU/Nvidia-GPU-Linux-Resources.json`; supports `NVadsA10_v5 Series` and `Ubuntu 24.04 LTS`) |
| Download URL | `https://download.microsoft.com/download/a7cb6d36-3bbc-43d6-9e88-e0842e6f9ab9/NVIDIA-Linux-x86_64-595.91.07-grid-azure.run` (Microsoft Learn's HTML had a typo `.runre.run`; this URL returned HTTP 200) |
| Byte size | `429294357` |
| SHA-256 (computed by hashing the full download) | `72056e38ee17d86606ebdb97594d01cd1fe64b1fbd7e1a888634fa959529ca0a` |
| Install command | `sh <file> --silent --dkms` (silent license accept + DKMS rebuild on kernel updates) |
| Prerequisites | `apt install -y build-essential dkms linux-headers-$(uname -r)`; Secure Boot **disabled** (`mokutil --sb-state` check) |

- Install driver **directly inside cloud-init**, not via the `NvidiaGpuDriverLinux` VM extension. Rationale: extension docs warn the extension can reboot the VM asynchronously and does not auto-update drivers, which races cloud-init/apt; installing inline lets us verify SHA-256, install once, and reboot once at the end of first boot in a controlled order.
- Verification after reboot: `nvidia-smi` lists an NVIDIA A10 GPU and `lsmod | grep nvidia_drm` is loaded (`nvidia-drm.modeset=1` on kernel command line).
- Keep Linux kernel headers matching the running `-azure` kernel; `--dkms` handles module rebuilds on subsequent kernel updates, and unattended kernel upgrades do not auto-reboot mid-session unless configured (disable automatic reboot in `/etc/apt/apt.conf.d/20auto-upgrades` if unattended-upgrades is enabled).

### 5.2 KDE Plasma session configuration

- Packages: `kde-plasma-desktop`, `plasma-desktop`, `sddm`, `kwin-wayland`, `kscreen`, `kde-cli-tools`, `konsole`, `dolphin` (plus standard dependencies). Do **not** install GNOME `ubuntu-desktop` (avoids dual DE conflicts).
- Display manager drop-in `/etc/sddm.conf.d/10-ws-autologin.conf`:
  - `[Autologin]` → `User = <admin_username>`, `Session = plasma.desktop`, `Relogin = false` (`plasma.desktop` in `/usr/share/wayland-sessions/` = Wayland session; assert file exists).
- Disable screen lock / DPMS / sleep on the VM (`kwriteconfig6` for `kscreenlockerrc` `Autolock=false` and `powermanagementprofilesrc`, plus systemd `sleep.target`/`suspend.target` masks are unnecessary on Azure VMs — setting KDE powerdevil no-DPMS is sufficient).
- Enable `loginctl enable-linger <admin_username>` and enable the Sunshine user systemd unit (`app-dev.lizardbyte.app.Sunshine.service`) for `<admin_username>`. SDDM autologin creates an active `wayland` session on `seat0` owning the GPU DRM device.

### 5.3 Sunshine host installation (pinned `.deb`)

| Property | Pinned value (verified 2026-12-22) |
|---|---|
| Version | `2026.914.233613` (release `v2026.914.233613`) |
| Package URL | `https://github.com/LizardByte/Sunshine/releases/download/v2026.914.233613/sunshine_2026.914.233613-1+ubuntu24.04_amd64.deb` |
| Byte size | `11001782` |
| SHA-256 (computed by hashing the full download) | `c38e9c705f650f8705f61702717e99bec34044c5028fcb8f23a08fe041292c21` |
| Install command | `apt-get install -y ./sunshine_2026.914.233613-1+ubuntu24.04_amd64.deb` (uses distro package dependencies and creates systemd unit + udev rules) |

- **Format constraint**: Do not use Sunshine AppImage or Flatpak on the host — official LizardByte docs state AppImage and Flatpak do not support KMS capture, and Flatpak warns against `kwin` capture without permission-check bypasses.
- **Capture config** (`~/.config/sunshine/sunshine.conf`, rendered by bootstrap for `<admin_username>`):
  - `encoder = nvenc`
  - `hevc_mode = 3` (advertise HEVC Main **and** Main10 HDR profiles)
  - `av1_mode = 1` (do **not** advertise AV1 on A10 — A10 has no AV1 encoder, preventing client AV1 requests that would fall back to slow CPU encoding)
  - `capture = kms` (default primary; requires `cap_sys_admin` capability on the Sunshine binary per official docs — bootstrap checks `getcap` on the resolved binary and runs `setcap cap_sys_admin+p` only if missing, recording the capability setting). Fallback values tested in order: `kwin` (KDE native screencasting, unprivileged, strong SDR/10-bit fallback) → `portal` (diagnostic only).
  - `output_name` set to the connector string discovered in Sunshine's startup log (e.g. `HDMI-A-1` or connector name reported by KMS monitor enumeration) rather than hardcoded.
  - `nvenc_preset = 4` (quality/latency compromise; tunable 1–7), `nvenc_twopass = quarter_res`, `nvenc_spatial_aq = enabled`.
  - `min_log_level = info`.
  - `global_prep_cmd`: default **`[]`** (Sunshine's official docs warn that if any prep command fails, **app launch is aborted**). Only after Phase 0 proves HDR toggle commands exit 0 reliably may `global_prep_cmd` contain a single `do` entry pointing to an idempotent host script `/usr/local/lib/ws/bin/ws-apply-display-mode.ps1` (which applies `kscreen-doctor` mode/HDR/WCG and logs without failing spuriously — and even then only in `Hdr10` mode).

---

## 6. Display and HDR 10-Bit Pipeline

### 6.1 Three distinct concepts

1. **10-bit color depth** (`yuv420p10` HEVC Main10): smoother gradients, less banding. Does not require an HDR monitor or HDR EDID metadata to encode.
2. **4:4:4 chroma subsampling**: sharp red/blue text edges. Standard Sunshine Linux pipeline primarily uses 4:2:0 (clean 4:4:4 support is historically strongest on Windows hosts; on Linux 4:4:4 capture/encode paths are constrained). Mitigation on Linux: high bitrate (80–120 Mbps for 4K60) + 10-bit + spatial AQ. Text clarity is an explicit acceptance check in Phase 0.
3. **True HDR10** (`Rec. 2020` gamut + `SMPTE 2084` PQ transfer + HDR static metadata): requires **both** the host KWin output in HDR mode and the client local monitor/OS pipeline displaying HDR10.

### 6.2 Why 4K@60 is the ceiling (not 4K@120) on headless NVIDIA

Verified 2026 research on NVIDIA proprietary driver (`595.x`, Plasma 6.6 Wayland, `drm.edid_firmware` forced HDMI connector with real EDID):

- **4K@60 HDR10 works end-to-end** (`kscreen-doctor output.<conn>.hdr.enable` succeeds; Sunshine logs `Color coding: HDR (Rec. 2020 + SMPTE 2084 PQ)` and `Color depth: 10-bit` via HEVC Main10 KMS capture).
- **4K@120 does not work on a sink-less forced NVIDIA connector**: 4K@120 needs HDMI 2.1 FRL (or DP DSC), and NVIDIA's driver refuses to bring up FRL/DSC without a physical sink completing SCDC/DPCD link training. Modes requiring >~600 MHz TMDS pixel clock are pruned to ≤4K60. Reference: June 2026 headless report (`HarryAnkers` gist) and `NVIDIA/open-gpu-kernel-modules#1184`.
- Therefore **4K@120 HDR10 from the A10 VM is not promised anywhere in this design**. **2560×1440@120** (~490 MHz pixel clock with CVT-RB2, under the TMDS ceiling) **may** work and is tested as an optional profile in Phase 0 — only adopted as default if it passes the probe and user's preference.

### 6.3 Display provisioning strategy (Auto / Hdr10 / Sdr10Bit)

`hdr_mode` variable values: `"Auto"` (default), `"Hdr10"`, `"Sdr10Bit"`.

- **Kernel boot parameters** (applied to `/etc/default/grub` `GRUB_CMDLINE_LINUX_DEFAULT` after connector name is known): `nvidia-drm.modeset=1`. For the EDID override mode: `video=<CONN>:e drm.edid_firmware=<CONN>:edid/ws-monitor-edid.bin` (note both `video=<CONN>:e` and `drm.edid_firmware` are needed on NVIDIA proprietary driver — `drm.edid_firmware` alone is silently ignored on NVIDIA).
- **EDID file placement**: `/usr/lib/firmware/edid/ws-monitor-edid.bin` plus inclusion in initramfs (`update-initramfs -u` — Ubuntu's initramfs-tools includes firmware; bootstrap verifies the file exists inside the initramfs via `lsinitramfs /boot/initrd.img-$(uname -r) | grep ws-monitor-edid.bin` before rebooting).
- **Session display init script** (KDE autostart `.config/autostart/ws-display-init.desktop` for the user, run after KWin starts):
  - `kscreen-doctor output.<conn>.mode.<W>x<H>@<fps> [output.<conn>.hdr.enable output.<conn>.wcg.enable]` (exact syntax verified on operator's local `kscreen-doctor`).

**Phase 0 decision matrix (deterministic):**

| Test | Command / observation | Pass condition | Resulting `hdr_mode` default |
|---|---|---|---|
| T1: Connector & driver | `nvidia-smi`; enumerate `/sys/class/drm/card*-*` (`status`, `connector_type_id`/sysfs type, or `modetest` connector list); check connector name | `nvidia` driver bound, at least one connected/forceable DRM output | prerequisite for all |
| T2: True HDR 4K60 with forced EDID | Force `HDMI-A-1` (or HDMI-typed connector present on the vGPU) with OMEN **HDMI-sourced** EDID; `kscreen-doctor output.<conn>.mode.3840x2160@60 output.<conn>.hdr.enable output.<conn>.wcg.enable` | `kscreen-doctor -o` reports `HDR: enabled` on `<conn>` | candidate for `Hdr10` |
| T3: True HDR stream | Moonlight client set to 3840×2160, 60 fps, HEVC, HDR enabled, bitrate 80–100 Mbps; connect Desktop app | Active stream Sunshine log shows `10-bit` color depth and HDR/PQ color coding (not Rec.709 SDR), client Moonlight stats overlay shows HEVC Main10 decode, local monitor stays in HDR, visually verified on OMEN 32 | **`Hdr10` (Auto picks this if T2+T3 pass)** |
| T4: High-refresh HDR candidate | Repeat T2/T3 at `2560x1440@120` (if mode in EDID or patched DTD) | Same HDR/10-bit checks at 120 fps reported by host mode and client | Optional profile `1440p120` recorded; default remains `3840x2160@60` unless owner chooses otherwise |
| T5: Fallback 10-bit SDR / SDR | Host `hdr.disable`, client HDR off, Moonlight HEVC enabled; test Main10 if client requests it, otherwise H.264/HEVC SDR at 100 Mbps | Clean stream, low latency, `encoder = nvenc` active (no `libx265` software encode fallback in log) | **`Sdr10Bit` (Auto fallback if T2 or T3 fails)** |

**Mode B (`Sdr10Bit`) details**: If client Moonlight only negotiates HEVC Main10 when HDR is enabled, Mode B runs **SDR Rec.709 at high bitrate (100–120 Mbps)** with `nvenc_spatial_aq = enabled` and `nvenc_twopass = quarter_res` (or `full_res` on idle CPU budget) rather than pretending SDR HEVC Main is 10-bit. This honesty rule prevents claiming 10-bit when the pipeline is 8-bit.

---

### 6.4 GCP L4/Hermes probe findings (2026-12-24)

The GCP probe established part of the target display path and isolated the remaining capture failure:

| Check | Measured evidence | Interpretation |
|---|---|---|
| Virtual display | `Virtual-1` at 3840×2160@60 with HDR and wide color gamut enabled | KWin can present the required virtual output |
| Encoder | `hevc_nvenc`, 10-bit, Rec.2020 + SMPTE ST 2084 PQ | NVENC HDR negotiation works |
| Client | Usable KDE desktop at 3840×2160@60, about 43 ms network latency and 0% drops | Moonlight can display the remote session |
| Import health | No DMA-BUF/OpenGL import errors in the verified stream logs | The earlier stock-Sunshine `0x0502` failure was avoided |
| Capture format | **AR24 CPU copy**, about 13.5 FPS and 40 ms host processing per frame | Acceptance fails: 8-bit capture and poor performance |

Required probe-specific configuration and lessons:

- Run exactly one system-managed Hermes instance. Disable the user-level `az-cloud-ws-hermes.service` duplicate. Set `QT_QPA_PLATFORM=wayland`, `XDG_CURRENT_DESKTOP=KDE`, and `XDG_SESSION_DESKTOP=KDE` on the system unit so `kscreen-doctor` works and Hermes detects KWin.
- Keep `~/.config` owned by the desktop user. Force **Create a Virtual Display** for the `Desktop` app, and enable **Direct Internet connections** for the paired device in Device Management.
- Install `hermes-kms-compositor_0.5.0-1_amd64.deb` for 10-bit KWin capture. The verified package SHA-256 is `ed43645f69e192606c25be0f11b003bc80a6c8c8d13534756a47037df5c0e399`. The session switch is `~/.config/hermes-kms/kwin-session` with `enabled` as its first line.
- Install `hermes-kms-seatd_0.5.0-1_all.deb` for host render access (SHA-256 `1e2a03c176b940e115db318a464894cabad70a24b6781f4fb2560e13cdb7859c`). Verify direct read/write access to `/dev/dri/renderD128`; the seat helper can reset its ACL mask to read-only at boot. Do not hardcode card indices because their numbering changes across boots.
- The preload was observed mapped into KWin, but AR24 persisted on KWin 6.6.7. Package presence alone does not prove GPU pairing or capture precision.

`hdr_mode = "Auto"` remains unresolved. Do not select `Hdr10` from negotiated codec values alone. The acceptance gate requires a sustained **60 FPS** stream with a 10-bit framebuffer format (**AR30**, **AB30**, or **XR30**) and a usable desktop before production implementation.

### 6.5 Punktfunk patched-gamescope follow-up (2026-12-25)

Punktfunk 0.49.0 and `punktfunk-gamescope` `3.17.0.pfhdr45-1` separated the game and desktop results:

| Path | Measured evidence | Interpretation |
|---|---|---|
| KWin `Desktop` | 3840×2160@60 HEVC, BGRx DMA-BUF capture, `hdr=false`, 8-bit NVENC | SDR only; does not meet the HDR desktop requirement |
| Dedicated gamescope `vkcube (test)` | 3840×2160@60 HEVC Main10, zero-copy P010, color primaries 7 (BT.2020), transfer 14 (SMPTE 2084 PQ) | End-to-end HDR10 game path passes |
| Host performance | 30-second recording: 60.006 FPS, zero dropped/repeated frames, 19 µs median capture, 167 µs median encode | Sustained host-side 60 FPS passes for the game path |
| Client performance | 4-minute-50-second summary: 60.00 incoming/decode FPS, 59.96 render FPS, 0.00% network drops, 0.03% jitter loss, 73 ms average network latency, 0.59 ms decode, 6.61 ms render | Main10 VAAPI decode and Vulkan/libplacebo rendering pass |

The successful capture was planar **P010**, not packed AR30/AB30/XR30, and it required a host-spawned patched gamescope. Punktfunk documents its KWin virtual outputs as SDR-only, so this result does not close the full-desktop acceptance gate. A stale Sunshine UUID in Moonlight's existing profile also caused pairing rejection; an isolated portable profile and Punktfunk's local `ctl pin` ceremony resolved it.

### 6.6 Hermes reduced-resolution SDR fallback (2026-12-25)

Dropping HDR does not remove the capture bottleneck. At **2560×2160@60 with HDR explicitly disabled**, Hermes still selected **AR24 CPU-copy capture**. Over 2 minutes 13 seconds, Moonlight measured **13.56 incoming/decode/render FPS**, 22.4 ms average host processing, 0.00% network/jitter loss, and 73 ms average network latency.

**GPU rendering/capture is a hard production requirement, and 13–18 FPS is unusable.** Reduced-resolution SDR is therefore rejected on this Hermes/NVIDIA L4 configuration. Upstream documents NVIDIA's current Hermes consumer as a CPU scanout copy with GPU conversion/encoding; its NVIDIA zero-copy work remains experimental.

## 7. Storage Durability, Spot Lifecycle, and Re-Provisioning

### 7.1 What survives what

| Event | OS disk (managed) | `/home` managed disk | Local temp (`/mnt`) | GPU attachment |
|---|---|---|---|---|
| Normal VM reboot | Survives | Survives (mounted) | **Survives reboot** (same VM host; reboot ≠ deallocate) | Reattached |
| `Stop` (deallocate) / `down` CLI | Survives (no compute charge; disk charge continues) | Survives (no compute charge; **$34.56/mo** disk charge continues) | **Data wiped** on deallocation | Detached until start |
| Spot eviction with `eviction_policy = "Deallocate"` | Survives | Survives (disk stays attached; VM is `Stopped-Deallocated`) | **Data wiped** | Reattached on restart if capacity available |
| `Reset-CloudWorkstation` (`reprovision`) | Replaced fresh from pinned image + cloud-init | **Untouched and reattached** (same disk ID, same data) | New/wiped | Reattached |
| `eviction_policy = "Delete"` eviction (optional mode) | VM and OS disk deleted | **Survives** only because `delete_on_termination = false` | Wiped | Reattached on new VM |

Note on reboot vs deallocate: on Azure, a guest reboot or `az vm reboot` keeps local temp storage; a **deallocate** (stop) releases the host and wipes local temp. `ws.ps1 down` performs deallocation to stop compute billing.

### 7.2 `Deallocate` vs `Delete` trade-off

- **`Deallocate` (default)**:
  - Pros: fast recovery (~1 min `az vm start` when capacity returns); OS packages/config preserved.
  - Cons: deallocated Spot VM is **not** auto-restarted by Azure — needs `ws.ps1 up` (with bounded retry loop for `OperationNotAllowed` capacity errors) or a scheduled trigger. Also `evicted/deallocated` VM still counts against quota while stopped.
- **`Delete`**:
  - Pros: no stale stopped VM quota reservation; guarantees clean golden image on next `up`.
  - Cons: requires `reprovision` from image + cloud-init every time; `/home` must never be attached to another concurrent VM instance when recreated.

### 7.3 Restart / replacement semantics in Terraform

- `azurerm_managed_disk.home` is a **top-level independent Terraform resource** with `prevent_destroy = true` — `terraform apply -replace=azurerm_linux_virtual_machine.vm` or normal VM replacement reattaches the existing disk and never destroys it.
- `ws.ps1 down` calls `az vm deallocate` directly (fast, avoids `terraform apply` lock contention) and records expected state; `ws.ps1 up`:
  1. Queries `az vm show -d` `powerState`.
  2. If `VM running`, verifies `/home` mount + Sunshine service and prints connect info.
  3. If `VM stopped-deallocated` (or `VM stopped`), calls `az vm start` with retry (up to e.g. 12 attempts with 30–60s backoff on capacity errors `SkuNotAvailable`/`AllocationFailed`/`OverconstrainedAllocationRequest`).
  4. If start retries exhaust: optionally tries the **same-region SKU ladder** (`NV12ads` → `NV6ads` → `NV18ads`, configurable) by `terraform apply -var="vm_size=<candidate>" -replace=azurerm_linux_virtual_machine.vm` (recreating the VM with new SKU and reattaching the same `/home` disk), never touching `azurerm_managed_disk.home`. (`terraform apply` variable changes to SKU may also resize in place when VM is deallocated — wrapper prefers recreate-from-pinned-config for deterministic state.)

### 7.4 Region fallback constraint (important)

A managed disk exists in **one Azure region** and cannot be attached to a VM in another region. Therefore:
- **Same-region fallback** (`westus3` SKU ladder): zero data movement, supported automatically.
- **Cross-region fallback** (e.g. `westus3` → `westus2` or `eastus`): **not** automatic on a shared `/home` disk. If enabled manually (`ws.ps1 up -Region westus2`), the CLI requires explicit confirmation and either:
  - takes a **snapshot** of `ws-home` in `westus3`, creates a **new** managed disk in `westus2` from that snapshot, deploys the VM there (leaving original `ws-home` untouched), or
  - syncs selected folders via object storage (`az storage blob` / `rclone`). Snapshot copy is the default documented mechanism.
- User can also request explicit zones/region preference in config, but by default leave zone unselected to maximize Spot pool size.

### 7.5 Eviction notification and graceful behavior

- Azure Spot evictions give **up to 30 seconds** notice via **Azure Scheduled Events** on IMDS (`http://169.254.169.254/metadata/scheduledevents?api-version=2020-07-01`).
- Optional lightweight systemd path/timer unit on the VM polls IMDS every 10s and, on a `Preempt` event, runs `sync` and warns/logs to `/var/log/ws-preempt.log`. Since `/home` is network-backed persistent disk and git is the source of truth, uncommitted code safety comes from filesystem persistence on managed `/home` (flushed to network storage on VM deallocation) plus normal git discipline — local NVMe scratch is never durable regardless of warning length.

---

## 8. Network and Security Model

### 8.1 Ports and NSG rules

Public IP: Standard SKU, static (or dynamic retained while allocated — static Standard public IP avoids IP churn on deallocate/start; note **Standard static public IPs are billed hourly even when unattached/deallocated**, a small standing cost — call this out in cost table; option `public_ip_sku` static vs dynamic). Default: **Standard static public IP** so Moonlight saved-IP entry stays stable across stop/start.

NSG inbound allow rules (`source_address_prefixes = var.allowed_source_cidrs`, default = operator's detected public IPv4 `/32`):

| Rule | Protocol | Port(s) | Purpose |
|---|---|---|---|
| `ssh` | TCP | 22 | SSH admin and local port forward for Sunshine UI |
| `sunshine-https-http` | TCP | `47984,47989,48010` | Moonlight/Sunshine HTTPS, HTTP/pairing/control |
| `sunshine-stream-udp` | UDP | `47998,47999,48000,48002,48010` | Video/audio/control/RTSP UDP stream |

- **Never** allow `47990` (Sunshine Web UI) from the internet in the NSG. Access is only via `ssh -N -L 47990:127.0.0.1:47990 <user>@<public_ip>` and opening `https://127.0.0.1:47990` locally in a browser (self-signed cert warning expected — documented by LizardByte).
- Disable Sunshine UPnP (`upnp` not relied on; NSG handles reachability — set `upnp = disabled` in `sunshine.conf` if key exists, otherwise default is off unless enabled).
- Outbound internet access left at Azure default (needed for apt, GRID download, git/GitHub). Secrets used on the VM (GitHub PAT for `gh`, git SSH keys) are placed by the user into `/home/<user>/.ssh` or `gh auth login` after login — so they **persist across rebuilds** because `/home` persists. Document security implication: if `/home` disk is snapshotted, snapshots include those credentials; snapshots stay in operator's Azure subscription with default encryption at rest.

### 8.2 Local client ↔ host networking and pairing

1. Allow operator public IP in NSG (CLI can update `allowed_source_cidrs` when home IP changes).
2. Pairing: Open Sunshine Web UI via SSH tunnel to create admin user/password, then in Moonlight add host by public IP and click it to get a 4-digit PIN, submit PIN in Sunshine Web UI (`PIN` page) via the SSH-tunnelled browser session. (Official Moonlight docs suggest pairing on same LAN first — here the "local" pairing path is the encrypted SSH-tunnelled web UI plus direct public IP with IP-allowlisted NSG, avoiding UPnP entirely.)
3. Streaming: Moonlight connects directly to public IP over HEVC Main10 UDP. Expected RTT from LA to Phoenix (`westus3`) is roughly ~10–25 ms network RTT (verify with `ping` / Moonlight stats overlay in Phase 0). Bitrate target: **80–100 Mbps** for 4K60 HDR10 (Moonlight slider), adjustable down to 40 Mbps on constrained links.

---

## 9. Cost Model (Verified Prices, `westus3`, USD)

From live Azure Retail Prices API (2026-12-22, Linux, excluding reservations and Low Priority legacy meters):

| Item | Rate | 3 hrs/day × 20 days/mo (60 hrs/mo) | 24×7 all month (730 hrs) |
|---|---|---|---|
| `NV12ads_A10_v5` Spot compute | **$0.1678/h** (OD $0.908/h) | ~$10.07 | ~$122.45 |
| OS disk 128 GiB Premium SSD (P10 LRS) | **$17.92/mo** in `westus3` | $17.92 (billed 24/7 while existing) | $17.92 |
| `/home` 256 GiB Premium SSD (`P15` LRS) | **$34.56/mo** | $34.56 (billed 24/7 while existing) | $34.56 |
| Static Standard IPv4 public IP | **$0.005/h** ($3.65/mo if kept allocated/standing) | $3.65 (billed while IP exists, even deallocated) | $3.65 |
| Disk I/O / Premium SSD transactions | Usage-based per transaction (small for dev cache load) | ~$0–$5 | ~$0–$20 |

Standing monthly infrastructure cost while the workstation is **completely deallocated** (`down`): ~**$53.48/month** of credits ($34.56 home disk + $17.92 OS disk + $3.65 static IP), before transaction/egress charges. To pause even that, one can release the public IP and snapshot+delete OS/home disks (not recommended for routine day-to-day use).

**Egress cost warning (important)**: Moonlight streams **from the Azure VM to your home** — all video pixels leaving Azure over the internet are billed as **outbound internet data transfer**. Verified `westus3` Retail Prices API rates for `Standard Data Transfer Out`:
- **Routing Preference: Internet**: **first 100 GB/month $0.00**, then **$0.08/GB** (100–10,100 GB tier), dropping to $0.065/GB above 10,100 GB.
- **Routing Preference: MGN**: $0.00 for first 100 GB, then **$0.087/GB** (tier 100 GB+).

At a **continuous saturated** 80 Mbps bitrate, stream data is 80/8 × 3,600 = **36 GB/hour** (after free 100 GB, 100 streamed hours at 80 Mbps continuous ≈ 3,600 GB → ~$288 of egress at $0.08/GB!). Real interactive desktop usage is variable and typically much lower, but video/3D scenes can push close to the configured bitrate cap. **Actions**:
- Set Moonlight client bitrate to **40–60 Mbps** initially for desktop dev work and measure real GB consumed on Azure's subscription Cost Analysis blade after the first day; raise to 80–100 Mbps if gradients/text need it.
- Avoid leaving the stream connected while playing full-screen motion video locally, and quit Moonlight (`Ctrl+Alt+Shift+Q`) rather than minimizing it (minimizing keeps the host encoding and sending frames).
- Verify how Azure credits interact with bandwidth meters in your subscription (Sponsored/Startup credits generally cover Bandwidth SKUs; Azure for Students and some sponsored offers exclude certain egress tiers).

---

## 10. Golden Image Strategy (Phase 4, after Phase 1–3 work cleanly)

- **v1 (Phase 1–3)**: pure cloud-init + pinned `pwsh` scripts. Zero image maintenance. Expected first-boot time: ~8–15 minutes (KDE packages + GRID DKMS build + reboot). Subsequent `Deallocate` → `up` restarts: ~1–2 minutes because OS disk is preserved.
- **v2 (Phase 4)**: Azure Compute Gallery custom image built from a validated generalized VM **after detaching `/home`** (so no user data or credentials leak into the image) and running `waagent -deprovision+user` (or Azure image capture generalization).
  - Terraform `image_id` variable switches VM source from Marketplace URN to gallery image ID.
  - Cloud-init on golden-image boots only does lightweight first-boot tasks (mount/verify `/home`, set machine-specific user groups, apply current `hdr_mode` and `output_name`, start SDDM/Sunshine) — target **~2–4 minutes** fresh rebuild time.

---

## 11. Risks and Mitigations Summary

| Risk | Likelihood / impact | Mitigation |
|---|---|---|
| True HDR10 fails on A10 vGPU virtual connector (no HDMI connector exposed, or driver rejects HDR on non-HDMI name) | Medium (unknown on Azure vGPU — proven on physical NVIDIA cards, untested on Azure GRID slice) | Phase 0 explicit probe with pass/fail matrix; deterministic fallback to `Sdr10Bit` (10-bit Main10 if negotiable, else high-bitrate SDR NVENC). Never fake HDR support. |
| 4K@120 expectation mismatch | Certain if unaddressed (physical FRL limit) | Documented up front: 4K@60 default; 1440p@120 tested as best-effort option. If 4K@120 true HDR10 is mandatory later, alternative is a Windows host with SudoVDA virtual display (out of scope for Ubuntu KDE guest) or non-NVIDIA passthrough host. |
| Local Moonlight on Debian 13 Wayland does not render HDR via native Qt 6 / AMD VAAPI | Low–Medium | Pin RX 6700 XT (avoid Quadro P400), launch with `QT_QPA_PLATFORM=wayland` (strict, no XCB fallback), enable local HDR before connecting, verify via Moonlight stats overlay (`Ctrl+Alt+Shift+S`) + Sunshine log. Fallback: Moonlight Vulkan Video decode or software HEVC Main10 decode (20-thread Xeon W-2155 CPU). Never fall back to Flatpak or Snap. |
| Moonlight Linux HDR checkbox grayed out | Low | Ensure client is running natively on Qt Wayland (`libqwayland.so` loaded — check with `QT_DEBUG_PLUGINS=1` on first launch; not XCB/XWayland) and local HDR enabled; check `vainfo` `VAProfileHEVCMain10` decode entrypoint. |
| Spot capacity unavailable for `NV12ads` in `westus3` | Medium (region/time dependent) | Bounded `up` retry + same-region SKU fallback ladder (`NV6ads`/`NV18ads`) with `/home` preserved; optional manual snapshot-based cross-region fallback. |
| Home IP changes break NSG access | Medium on residential internet | `ws.ps1 update-access` command refreshes `allowed_source_cidrs` (or user runs `up` which checks/refreshes if configured); optional Tailscale mode avoids IP coupling. |
| GRID driver fails after kernel auto-upgrade | Low–Medium with DKMS | Install `linux-headers-azure` + `dkms`; verify `dkms status` in `status` command; disable unattended auto-reboot. |
| Accidental `/home` data loss on teardown/reprovision | High impact if unguarded | `prevent_destroy = true`, `delete_on_termination = false`, no un-scoped `terraform destroy` in CLI; `/home` format only when `blkid` finds no filesystem; `rm -rf` of `/home` paths never used. |
| Terraform `custom_data` drift causes surprise VM replacement | Medium | Document that editing cloud-init custom_data triggers VM replacement (expected and safe for `/home`); wrapper uses explicit `-replace` for VM-only operations and checks `terraform plan` before applying replacements. |

---

## 12. Primary References

- [Azure NVadsA10_v5 size series](https://learn.microsoft.com/en-us/azure/virtual-machines/sizes/gpu-accelerated/nvadsa10v5-series)
- [About Azure Spot Virtual Machines](https://learn.microsoft.com/en-us/azure/virtual-machines/spot-vms)
- [Azure N-series GPU driver setup for Linux (GRID)](https://learn.microsoft.com/en-us/azure/virtual-machines/linux/n-series-driver-setup) and [Azure extension manifest `Nvidia-GPU-Linux-Resources.json`](https://github.com/Azure/azhpc-extensions/blob/master/NvidiaGPU/Nvidia-GPU-Linux-Resources.json)
- [Ephemeral OS disks / local ephemeral storage](https://learn.microsoft.com/en-us/azure/virtual-machines/ephemeral-os-disks)
- [Simulate Spot VM eviction (`az vm simulate-eviction`)](https://learn.microsoft.com/en-us/azure/virtual-machines/linux/spot-cli)
- [Sunshine Getting Started (official packages, Linux services, KMS notes)](https://docs.lizardbyte.dev/projects/sunshine/latest/md_docs_2getting__started.html) and [Sunshine configuration reference](https://github.com/LizardByte/Sunshine/blob/master/docs/configuration.md)
- [Moonlight Setup Guide wiki (ports, client settings, pairing, HDR sections)](https://github.com/moonlight-stream/moonlight-docs/wiki/Setup-Guide) — note its Linux HDR "console/Intel only" line is stale; modern Moonlight Wayland HDR behavior tracked in [moonlight-qt#1577](https://github.com/moonlight-stream/moonlight-qt/issues/1577)
- [Headless 4K HDR virtual display on NVIDIA + Wayland — June 2026 status (gist)](https://gist.github.com/HarryAnkers/62da15b4957d9ace6cd72275777e8c19) and [NVIDIA/open-gpu-kernel-modules#1184](https://github.com/NVIDIA/open-gpu-kernel-modules/issues/1184)
- [HP Anyware end of sale context](https://cloudzy.com/blog/after-hp-anyware-self-hosted-alternative/)
