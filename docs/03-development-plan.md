# 03 — Development and Implementation Plan

**Prerequisite to implementation:** owner reviews and approves [`01-design.md`](01-design.md) and [`02-architecture-guide.md`](02-architecture-guide.md). No Terraform or script code is written before that approval.
**Reference operator environment:** local machine is Debian 13 (`trixie`) KDE Plasma Wayland, `pwsh` and `terraform` already installed. Azure CLI **2.94.1** is installed user-locally at `~/bin/az`; `vainfo` **2.22.0** is installed at `~/.local/bin/vainfo`. Moonlight **6.2.0** is built and installed with a PowerShell launcher at `~/.local/bin/moonlight`; native Wayland, AMD decode, and Vulkan HDR10 capability are verified using user-local Mesa **26.1.6**.

---

## 1. Deliverables

1. Terraform root module (`infra/terraform/`) for the durable workstation stack + independent Spot probe root module (`infra/probe/`).
2. cloud-init template (`infra/cloud-init/cloud-config.yaml.tftpl`) and guest-side PowerShell bootstrap scripts (`scripts/bootstrap/`).
3. PowerShell module `AzCloudWs` (`src/AzCloudWs/`) + friendly CLI entry script (`scripts/ws.ps1`) + EDID helper scripts.
4. Pester 5 unit tests (`tests/`) with `> 85%` code coverage of PowerShell functions and mock-based tests (never touch real Azure in unit tests).
5. Validation gate script (`scripts/validation.ps1`) running Pester coverage + Terraform `fmt`/`validate` + basic markdown/shell checks.
6. Filled `docs/probe-results.md` recording measured Phase-0 probe facts from real logs (not assumed values) and updating `01-design.md` / `04-setup-guide.md` with the verified connector name and HDR outcome.

### Approved production decisions (2026-12-25)

The production target is eastus `Standard_NV12ads_V710_v5` with Ubuntu 26.04, Hermes 0.8.1 / Hermes-KMS 0.5.0, and the exact AMD/KWin configuration that passed full-desktop HDR. Persistent storage is **1 TiB Premium SSD P30 OS** (5,000 IOPS / 200 MB/s, $135.17/month) plus **512 GiB Premium SSD v2 `/home`** (22,800 IOPS / 540 MB/s, $158.95/month). Premium SSD v2 is not valid for the VM boot disk. Local NVMe is disposable `/mnt/scratch` only; ephemeral OS is rejected because stop-deallocate is unsupported. The full approved specification is [`docs/superpowers/specs/2026-12-25-amd-v710-production-design.md`](superpowers/specs/2026-12-25-amd-v710-production-design.md).

The earlier A10/westus3/Sunshine implementation direction is superseded. Probe findings are inputs to this implementation, not further prerequisites.

Provisioning, reprovisioning, and pairing are noninteractive: saved plans and the baseline image rebuild the VM while `/home` preserves pairing state. Automated helpers generate ephemeral Hermes admin credentials in memory for API pairing, with no manual Web UI step.

After the first validated deployment, capture managed-disk snapshots of both disks and publish the OS snapshot as Compute Gallery image version `ubuntu26-v710-v1`. Reprovisioning uses that image with the existing `/home` disk; rollback restores to new disks instead of overwriting active data.

### Completed probe exclusion (2026-12-24)

The disposable GCP `g2-standard-12` / NVIDIA L4 Windows Server 2022 probe verified that an OMEN DisplayPort EDID override enables 3840×2160 and that Parsec can stream 10-bit HEVC using AMD software decoding. It did **not** satisfy HDR: Windows `DisplayConfigGetDeviceInfo` returned `advancedColorSupported = false`, and Parsec's current documentation explicitly says it does not support HDR. The VM is stopped with its disk preserved. Do not repeat the Windows Server 2022 + Parsec HDR probe; evaluate Linux EVDI + KDE + Sunshine or a different Windows/OS + Sunshine path instead.

### GCP L4/Hermes probe result (2026-12-24)

**Status: partial; Phase 0 remains open.** The following were measured against the real GCP VM and local Moonlight client:

- Pairing and Direct Internet access work. One system-managed Hermes instance and the expected listeners are healthy. The duplicate user-level service is disabled.
- `Virtual-1` reaches 3840×2160@60 with HDR/WCG. A usable KDE desktop streams with HEVC 10-bit HDR, Rec.2020 + SMPTE ST 2084 PQ, about 43 ms network latency, 0% drops, and no DMA-BUF/OpenGL import errors.
- The first 4K60 HEVC Main10 SDR stream also passed, establishing the fallback path.
- Full T3 acceptance fails because capture remains **AR24 CPU copy**. The measured slow path was about **13.5 FPS** and **40 ms host processing per frame**. A sustained 60 FPS, 10-bit GPU-captured stream is not proven.

Probe configuration now present on the stopped VM:

- Hermes system unit: `QT_QPA_PLATFORM=wayland`, `XDG_CURRENT_DESKTOP=KDE`, `XDG_SESSION_DESKTOP=KDE`.
- `Desktop` forces its virtual display. The desktop user's `.config` ownership is corrected.
- Official `hermes-kms-compositor_0.5.0-1_amd64.deb`, verified against the release `SHA256SUMS` (`ed43645f69e192606c25be0f11b003bc80a6c8c8d13534756a47037df5c0e399`), plus `~/.config/hermes-kms/kwin-session` containing `enabled`.
- Official `hermes-kms-seatd_0.5.0-1_all.deb`, verified against the release `SHA256SUMS` (`1e2a03c176b940e115db318a464894cabad70a24b6781f4fb2560e13cdb7859c`). Verify direct read/write access to `/dev/dri/renderD128`; the seat helper can reset its ACL mask to read-only at boot.

Before Phases 1–3, resume with owner-approved compute and investigate compositor pairing on KWin 6.6.7. Verify the 10-bit framebuffer format (**AR30/AB30/XR30**) and sustained 60 FPS with a usable desktop. Do not count codec negotiation alone as T3 completion.

### Punktfunk follow-up result (2026-12-25)

Punktfunk 0.49.0 with `punktfunk-gamescope` `3.17.0.pfhdr45-1` proves the **dedicated game** branch: 3840×2160@60 HEVC Main10, zero-copy P010 BT.2020/PQ, 60.006 host FPS with zero drops/repeats in the 30-second recording, and 60.00 decode / 59.96 render FPS over the full client session. This test is complete and should not be repeated as a substitute for desktop acceptance.

The KWin `Desktop` branch negotiated 8-bit SDR, so Phase 0 remains open. The next probe must demonstrate a usable full desktop with 10-bit GPU capture at sustained 60 FPS. Punktfunk's successful capture was P010, not the previously assumed packed AR30/AB30/XR30 formats; record the actual format when evaluating later paths.

### Hermes SDR fallback result (2026-12-25)

A 2560×2160@60 SDR fallback test failed with **13.56 incoming/decode/render FPS** over 2 minutes 13 seconds and **AR24 CPU-copy capture**. Average host processing was 22.4 ms, with 0.00% network/jitter loss and 73 ms average network latency.

The owner requires GPU rendering/capture and rejects 13–18 FPS. Do not spend further probe cycles on reduced-resolution Hermes variants on this L4 configuration. Future candidates must demonstrate their GPU capture architecture before a client launch, then sustain 60 FPS on a usable desktop.

### AMD V710 / Hermes result (2026-12-25)

The eastus AMD V710 probe reached 2560×2160@60 SDR with host-confirmed zero-copy DMA-BUF capture and `hevc_vaapi`, plus 8-bit HEVC Main/NV12 encoding. It nevertheless failed acceptance with **13.56 incoming/decode/render FPS** over 2 minutes 28 seconds, 5.9 ms host processing, 0.66 ms decode, 0.00% network/jitter loss, and 68 ms average network latency. The exact host frame-pacing cause remains unproven.

The VM was deallocated after testing and had no persistent `/home` disk. Do not repeat this configuration without new evidence addressing host-side frame delivery.

A follow-up renderer-only probe passed: KWin used only connected `Virtual-1` as primary and Wayland EGL reported **AMD Radeon PRO V710**, with no software-fallback messages after a KWin restart. The working configuration uses `initial_enabled=1`, a udev `/dev/amd-v710-render` alias, `KWIN_RENDER_NODES=/dev/amd-v710-render`, and `KWIN_DRM_DEVICES=/dev/amd-v710-render:/dev/dri/by-path/platform-hermes-kms.0-card`. Hermes was masked for the check, then unmasked and left enabled but inactive.

The subsequent SDR stream measured **59.71 incoming/decode FPS and 59.70 render FPS** with 0.00% network loss. HEVC Main10 HDR measured **59.69 incoming/decode FPS and 59.60 render FPS**, with 0.00% network loss and 0.14% jitter loss. Live HDR overlay showed **60.36 FPS**. The production display gate passed; the approved specification is `docs/superpowers/specs/2026-12-25-amd-v710-production-design.md`.

---

## 2. Planned File Layout

```
az-cloud-ws/
├── README.md
├── AGENTS.md
├── .gitignore
├── config/
│   ├── workstation.defaults.json
│   └── edid/
│       ├── README.md
│       ├── omen-32-oled-dp-edid.bin         # present (384 B, DP EDID)
│       └── omen-32-oled-hdmi-edid.bin       # captured by operator in Phase 0A (gitignored)
├── docs/
│   ├── 01-design.md
│   ├── 02-architecture-guide.md
│   ├── 03-development-plan.md
│   ├── 04-setup-guide.md
│   └── probe-results.md                     # Phase 0 output (measured evidence)
├── infra/
│   ├── probe/                               # Disposable probe root module (NO /home disk, destroyable)
│   │   ├── main.tf
│   │   ├── variables.tf
│   │   └── outputs.tf
│   ├── terraform/                           # Durable workstation root module
│   │   ├── versions.tf                      # required_providers azurerm version = "= 4.81.0"
│   │   ├── main.tf                          # RG, VNet, subnet, NSG, public IP, NIC
│   │   ├── compute.tf                       # VM + os_disk + data disk attachment + custom_data
│   │   ├── storage.tf                       # azurerm_managed_disk.home with prevent_destroy
│   │   ├── variables.tf
│   │   ├── outputs.tf
│   │   └── terraform.tfvars.example
│   └── cloud-init/
│       └── cloud-config.yaml.tftpl          # Installs pwsh + pulls/passes bootstrap scripts + runs orchestrator
├── scripts/
│   ├── ws.ps1                               # Subcommand dispatcher: up, down, status, reprovision, connect, update-access
│   ├── validation.ps1                       # -Step All | Unit | Terraform
│   ├── bootstrap/
│   │   ├── Invoke-WsBootstrap.ps1           # Top-level guest orchestrator (idempotent, logs, sentinel)
│   │   ├── Initialize-HomeDisk.ps1          # LUN0 detect, mkfs only if no FS, fstab UUID, verify mount
│   │   ├── Install-GridDriver.ps1           # Secure Boot check, pinned URL+SHA256 download, --silent --dkms
│   │   ├── Install-DesktopStack.ps1         # KDE Plasma, SDDM autologin, pinned Sunshine .deb, config, linger
│   │   ├── Install-SddmAutoLogin.ps1         # Drop-in + session verification helper
│   │   ├── ws-apply-display-mode.ps1        # kscreen-doctor atomic mode/HDR/WCG apply + verification log
│   │   └── Set-GrubNvidiaOptions.ps1        # nvidia-drm.modeset=1 + optional forced connector EDID args + initramfs verify
│   ├── client/
│   │   ├── Install-MoonlightClient.ps1      # Pinned source build (system Qt 6 Wayland) + local decode checks (Debian 13; no Flatpak/Snap)
│   │   ├── Save-MonitorEdid.ps1             # Read-only copy of local EDID + CTA-861 block summary + sha256
│   │   └── Connect-Moonlight.ps1            # Optional helper launching native Moonlight with strict Wayland env pins + host IP
│   ├── image/
│   │   └── New-WorkstationGoldenImage.ps1   # Phase 4 only: generalized image capture in Azure Compute Gallery
│   └── lib/
│       └── ExternalTools.ps1                # Thin wrappers Invoke-AzCli / Invoke-TerraformCli (mock seam for tests)
├── src/
│   └── AzCloudWs/
│       ├── AzCloudWs.psd1
│       ├── AzCloudWs.psm1                   # Dot-sources public/private functions
│       ├── Public/
│       │   ├── Start-CloudWorkstation.ps1
│       │   ├── Stop-CloudWorkstation.ps1
│       │   ├── Get-CloudWorkstation.ps1
│       │   ├── Reset-CloudWorkstation.ps1
│       │   ├── Connect-CloudWorkstation.ps1
│       │   ├── Update-CloudWorkstationAccess.ps1
│       │   └── Invoke-CloudWorkstationProbe.ps1
│       └── Private/
│           ├── Get-WsTerraformPlanActions.ps1  # Parse plan JSON; hard-block any delete of managed home disk
│           ├── Wait-WsAzurePowerState.ps1
│           ├── Wait-WsSshReady.ps1
│           ├── Invoke-WsSshCommand.ps1
│           ├── Get-WsQuotaReport.ps1
│           └── Resolve-WsSkuCandidates.ps1
└── tests/
    ├── Public/*.Tests.ps1
    └── Private/*.Tests.ps1
```

### Public function ↔ CLI mapping

| `scripts/ws.ps1 <verb>` | PowerShell function (`AzCloudWs`) | Side effect on Azure |
|---|---|---|
| `up` | `Start-CloudWorkstation` | Creates stack via Terraform if absent; else `az vm start` with bounded capacity retries and optional same-region SKU fallback |
| `down` | `Stop-CloudWorkstation` | `az vm deallocate` (stops compute charges; keeps OS disk, `/home` disk, static IP — standing storage/IP charges continue) |
| `status` | `Get-CloudWorkstation` | Read-only: VM power state, public IP, `/home` mount check (if running), Sunshine local listener check, quota headroom |
| `reprovision` | `Reset-CloudWorkstation` | Runs `terraform plan` safety check (hard-blocks `/home` delete), then applies `-replace` on VM (and dependent attachment) preserving `azurerm_managed_disk.home` |
| `connect` | `Connect-CloudWorkstation` | Opens SSH session, or with `-Tunnel` opens `ssh -N -L 47990:127.0.0.1:47990` background process and prints Moonlight host IP |
| `update-access` | `Update-CloudWorkstationAccess` | Updates NSG source CIDRs to supplied CIDR or current public IPv4 `/32` |
| `probe` (Phase 0) | `Invoke-CloudWorkstationProbe` | Provisions disposable probe VM via `infra/probe/`, runs T1–T5 checks, writes `docs/probe-results.md`, offers/executes probe teardown |

---

## 3. Phased Implementation

### Phase 0 — Local Preparation, Quota Gate, and Real Hardware/HDR Probe

**Goal:** prove or refute true HDR10 on an A10 vGPU slice before designing production bootstrap around a specific connector/EDID, and verify subscription/quota/bandwidth mechanics. Total cloud compute cost target for all of Phase 0: **< $5 of Azure credits**.

#### 0A — Local Moonlight client install and EDID capture

Tasks:
1. Run `scripts/client/Install-MoonlightClient.ps1` (or manual steps in `04-setup-guide.md` §1 — **never** use Flatpak or Snap):
   - Install Debian 13 native build + runtime packages via `apt` (incl. `qmake6`, `qt6-base-dev`, `qt6-declarative-dev`, `qt6-svg-dev`, `qt6-wayland`, `libva-dev`, `libsdl2-dev`, `libsdl2-ttf-dev`, FFmpeg dev libs, `libplacebo-dev`, and `qml6-module-*` runtime modules — exact verified list in `04-setup-guide.md` §1.1).
   - Clone `https://github.com/moonlight-stream/moonlight-qt.git` to `~/.local/src/moonlight-qt`, `git checkout de2467e433821664cdd2224aad8c89a625be1ad9` (tag `v6.2.0`), `git submodule update --init --recursive`, `qmake6 moonlight-qt.pro "CONFIG+=release"`, `make -j$(nproc) release`.
   - Install `app/moonlight` to `~/.local/bin/moonlight` (user-local, on `PATH`, no sudo install needed). Never silently fall back to Flatpak/Snap or the XCB-only AppImage.
   - Launch with `QT_QPA_PLATFORM=wayland` (strict, no `;xcb` fallback), `LIBVA_DRIVER_NAME=radeonsi`, `MESA_VK_DEVICE_SELECT=1002:73df`; verify `libqwayland.so` loads (`QT_DEBUG_PLUGINS=1`).
   - Install `vainfo` (`sudo apt install -y vainfo` + `libdrm2` already present) and verify RX 6700 XT lists `VAProfileHEVCMain10 : VAEntrypointVLD` and `VAProfileHEVCMain : VAEntrypointVLD`.
2. Confirm local HDR already enabled on target local monitor (`kscreen-doctor -o` shows `HDR: enabled` — already true on `DP-2` and `DP-3` today).
3. Run `Save-MonitorEdid.ps1` over the **HDMI** cable connection from RX 6700 XT (`card0-HDMI-A-1`) to OMEN HDMI input:
   - Produces `config/edid/omen-32-oled-hdmi-edid.bin`.
   - Validates EDID block checksums (base block byte sum mod 256 == 0; each extension block sum mod 256 == 0) and prints CTA-861 data blocks confirming HDR Static Metadata (`tag=7, ext_tag=6`) and HDMI Forum VSDB (`tag=3`, OUI bytes `c4 5d 37`).

**Gate 0A:** HDMI EDID checksum-valid with HDR Static Metadata and `c45d37` block present. If operator has no spare HDMI cable at that moment, Phase 0 probe starts with DP EDID for 10-bit SDR and HDMI EDID step is executed before T3 true-HDR test — Gate 0A must still pass before T3 can pass.

#### 0B — Azure CLI, auth, offer, and quota preflight

Tasks:
1. Install `az` CLI on Debian 13 via official Microsoft installer (downloaded script inspected/run — see setup guide §4).
2. `az login` → set target subscription → confirm subscription ID, offer support for Spot (`0036P`/`0136P`/`003P`/EA/CSP; check Azure for Students restrictions if that's what credits are on).
3. Check quotas in `westus3` (`Get-WsQuotaReport`):
   - Regional Spot vCPU quota and family vCPU quota (`NVadsA10` family name value from `az vm list-usage`).
   - Request increases via Portal (or CLI where supported) for target family (e.g. 12 vCPU for `NV12ads`, 24 vCPU headroom for ladder options `NV6ads`/`NV18ads` — note `NV18ads` is 18 vCPU; a 24 vCPU family quota covers `NV12` (12) and `NV6` (6) but not `NV18` (18) simultaneously — quota requests are per family not per concurrent SKU unless sizes share family; verify exact family strings from `az vm list-usage`).
4. Also query `westus3` `Standard Data Transfer Out` current subscription usage/budgets and recommend setting an **Azure budget alert** (e.g. $20 threshold) on the subscription so forgotten streaming or 24/7 runs cannot silently burn credits.

**Gate 0B:** `az account show` green; family quota limit ≥ 12 and regional Spot vCPU quota ≥ 12 in `westus3` (request may take minutes to hours; Phase 0D blocks until granted).

#### 0C — Probe Terraform (`infra/probe/`) and probe runner

Tasks:
1. Minimal Terraform module `infra/probe/` creating a **separate** disposable resource group `rg-az-cloud-ws-probe`, NSG (operator `/32` CIDR on SSH + Moonlight ports, no 47990), static Standard public IP, VM (`size` variable, `priority = "Spot"`, `eviction_policy = "Deallocate"`, `max_bid_price = -1`, `secure_boot_enabled = false`, `vtpm_enabled = false`, `security_type` unset = Standard, image `Canonical:ubuntu-24_04-lts:server`), and small cloud-init that installs `pwsh` + base packages and enables SSH. **No `/home` data disk in probe module** — makes teardown trivial and 100% safe.
2. Implement `Invoke-CloudWorkstationProbe` to run Phase-0 checks over SSH and copy `docs/probe-results.md` raw evidence.

#### 0D — Execute probe matrix (T1–T5 from design §6.3)

Record in `docs/probe-results.md`:
- Exact VM size, image version resolved, subscription offer type, quota observed, boot timestamps (time from `az vm create` to SSH ready, time from reboot to Sunshine ready).
- `nvidia-smi` output; `mokutil --sb-state` output; `lspci` GPU line.
- Enumerated `/sys/class/drm/card*-*` connectors (connector type sysfs file if present — `/sys/class/drm/cardX-Y/connector_type_id` or `modetest` output from `libdrm-tests` / `kms` tools installed on VM) before and after forcing connector + EDID.
- `edid-decode` or Python CTA summary of active EDID on `<conn>` (must list HDR Static Metadata and HDMI Forum VSDB).
- Kernel cmdline (`cat /proc/cmdline`) confirming `drm.edid_firmware` + `video=<conn>:e` and `nvidia-drm.modeset=1` active.
- `lsinitramfs` check that EDID `.bin` is inside initramfs.
- `kscreen-doctor -o` before/after `hdr.enable` (exit code and `HDR:` state).
- Stream results from local Moonlight 6.2.0 native Qt 6 Wayland build at:
  - `3840x2160@60` HDR10 (80 Mbps): Sunshine log lines captured for `Creating encoder`, `Color coding`, `Color depth`; Moonlight stats overlay values (resolution, fps, codec — screenshot or manual transcription into table; network RTT).
  - `2560x1440@120` HDR10 (80 Mbps): mode presence (`kscreen-doctor` Modes list — if 120 Hz mode missing from EDID, log `mode-not-in-edid` rather than failing silently; optionally patch unused DTD slot with `2560x1440@120` CVT-RB2 modeline and re-check sum byte — clearly labeled experimental).
  - `3840x2160@60` SDR fallback: verify encoder is `hevc_nvenc` (and record whether client negotiates HEVC Main10 or Main without HDR enabled).
- Run simulated eviction on probe VM with `eviction_policy = Deallocate` via `az vm simulate-eviction --resource-group rg-az-cloud-ws-probe --name <probe-vm>` (run only when stream test is done — interrupts session for real) and record actual `powerState` outcome, `/mnt` local temp wipe check (write marker file on `/mnt` beforehand and verify gone after restart), and `az vm start` recovery time.

**Deterministic exit rules:**
- If T2+T3 pass with real HDR/PQ + Main10 log evidence → production default `hdr_mode = "Auto"` resolves to `Hdr10`, `display_profile = "3840x2160@60"` (and record verified connector name + `kscreen` output string in `config/workstation.defaults.json`).
- If T4 (`2560x1440@120` HDR) also passes cleanly → documented as available `display_profile` option; keep `3840x2160@60` default unless owner says to make `1440p120` the default.
- If T2 or T3 fails on the A10 slice → set production default resolution of `hdr_mode` to `Sdr10Bit` in `config/workstation.defaults.json` and document the exact failure output in `probe-results.md`. Do not promise true HDR10 in operator docs in that case.
- Destroy `infra/probe/` (`terraform destroy` inside `infra/probe` only — allowed because `infra/probe` never contains a `/home` disk or `prevent_destroy` resource) and verify `rg-az-cloud-ws-probe` deleted so probe doesn't burn credits.

---

### Phase 1 — Durable Terraform Module and Guest Bootstrap Scripts

**Goal:** reproducible end-to-end VM + `/home` + driver + Plasma + Sunshine stack via Terraform and cloud-init.

Tasks:
1. Author `infra/terraform/` (versions.tf, main.tf, compute.tf, storage.tf, variables.tf, outputs.tf, terraform.tfvars.example):
   - Pin `azurerm` provider exact version `version = "= 4.81.0"` in `versions.tf` and keep generated `.terraform.lock.hcl` (do not gitignore `.terraform.lock.hcl`).
   - `azurerm_managed_disk.home` with `lifecycle { prevent_destroy = true }`, 256 GiB Premium_LRS (`P15` tier), `tags`.
   - Attachment `lun = 0`, `saved-plan no-delete guard`, `caching = "None"`.
   - VM `priority = "Spot"`, `eviction_policy`, `max_bid_price = -1`, `secure_boot_enabled = false`, `vtpm_enabled = false`, `image_version` variable (default resolved pinned version recorded from Phase 0).
   - `custom_data = base64encode(templatefile(...))` rendering non-secret parameters (`admin_username`, `vm_sku`, `hdr_mode`, `display_mode`, `connector_name`, `edid_sha256`, URLs/SHA-256s for pinned GRID & Sunshine).
2. `cloud-config.yaml.tftpl`:
   - `write_files` embeds the bootstrap `.ps1` scripts (or renders a self-contained tarball/`pwsh` script bundle inline — embedding scripts directly via cloud-init `write_files` `encoding: b64` is cleanest: **no internet GitHub repo dependency** and works in a private/unpublished repo! Choose `write_files` base64 embedding of `scripts/bootstrap/*.ps1` plus minimal shell script `/tmp/run-ws-bootstrap.sh` to install `pwsh` tarball (pinned version + SHA-256) and invoke `pwsh -NoProfile -File /usr/local/lib/ws/Invoke-WsBootstrap.ps1`).
   - Include EDID binary in `write_files` `encoding: b64` only if `hdr_mode`/`connector_name` configured — avoids shell-quoting bugs (`templatefile` of binary is unsafe; base64 encode via Terraform `filebase64()` in `custom_data` template variables — `templatefile` with `${edid_b64}` variable supplied via `filebase64(var.edid_path)`). Pass EDID as base64 **variable** to `templatefile`, never interpolate raw binary into template text.
3. Guest bootstrap functions (idempotent — safe to re-run):
   - `Initialize-HomeDisk.ps1` (exact logic in `01-design.md` §4.3).
   - `Install-GridDriver.ps1` (pinned URL + SHA-256 verify + `--silent --dkms`, Secure Boot assert, `nvidia-drm.modeset=1` in GRUB).
   - `Install-DesktopStack.ps1` (KDE packages, Sunshine pinned `.deb` + SHA-256, `getcap`/`setcap` check, `sunshine.conf` with `hevc_mode = 3`, `av1_mode = 1`, `capture = kms` or `kwin` per probe outcome, SDDM autologin config, linger, systemd user unit enable, KDE power/screen-lock disable, autostart entry calling `ws-apply-display-mode.ps1`).
   - `ws-apply-display-mode.ps1` (`kscreen-doctor` atomic call, post-verify `HDR:` state, writes `/var/log/ws-display-mode.log`).
4. Set-GrubNvidiaOptions.ps1 applies optional EDID parameters only when `edid_path` non-empty and verifies initramfs contains EDID via `lsinitramfs` before reboot.
5. First boot ends with single controlled reboot after `sddm` enabled and `/var/lib/ws/bootstrap-complete.json` written.

Acceptance criteria (Phase 1):
- Fresh `terraform apply` reaches `/var/lib/ws/bootstrap-complete.json` within 20 minutes with exit-0 health checks.
- `findmnt /home` source UUID matches `azurerm_managed_disk.home` UUID; `~/.config/sunshine/` exists on `/home`.
- `nvidia-smi` works after final reboot; `sddm` active; `loginctl` user session `Type=wayland` and `Active=yes`; `getcap` on Sunshine binary matches KMS requirement (or `capture = kwin` configured).
- Re-running bootstrap scripts over SSH exits 0 with no disk reformat, no duplicate fstab lines, and no duplicate SDDM config corruption.
- Deallocate → start cycle (`ws.ps1` underlying commands or `az vm deallocate`/`start`) returns `/home` mounted and previous home files intact; marker file created on `/mnt` before deallocate is **gone** after start (proves local temp ephemerality expectation).

---

### Phase 2 — PowerShell Module `AzCloudWs` and CLI `ws.ps1`

**Goal:** operator never touches raw `terraform` or `az` for normal operations.

Design details:
- Functions defined in `src/AzCloudWs/Public/*.ps1` and `Private/*.ps1`; module manifest `AzCloudWs.psd1` with `FunctionsToExport` listing only the 7 public functions.
- External tool seam: `Invoke-AzCli` and `Invoke-TerraformCli` in `scripts/lib/ExternalTools.ps1` / module private helpers — every external command runs via `& az ...` / `& terraform ...` inside these functions, checks `$LASTEXITCODE`, and surfaces stderr with non-zero failure rather than returning partial text (unless `-AllowFailure` passed for read-only probes).
- `Start-CloudWorkstation`:
  - Parameter set: `[-Region <string>]` (default from config `westus3`), `[-Size <string>]`, `[-SkuFallback]` (bool, default `$true` for explicit retry ladder or config flag), `[-AllowedCidr <string[]>]`, `[-SubscriptionId <guid-string>]`.
  - Detects existing state: reads Terraform outputs (`terraform output -json`) or Azure tag lookup by RG name; verifies operator's current public IP is inside `allowed_source_cidrs` (offer `-RefreshAccess` to update automatically if missing — never silently widen NSG to `0.0.0.0/0`).
  - Restart retry on capacity errors: matches error codes `AllocationFailed`, `OperationNotAllowed` with `Allocation`/`capacity` message, `SkuNotAvailable`, `OverconstrainedAllocationRequest` — exponential backoff 30s → max 60s, max 12 attempts (~10 min ceiling). Non-capacity errors (quota exceeded, authentication, policy) **fail immediately** with exact remediation message (do not blindly retry auth/quota errors!).
  - SKU fallback in same region: candidate order from config `skuLadder` (`Standard_NV12ads_A10_v5`, `Standard_NV6ads_A10_v5`, `Standard_NV18ads_A10_v5`), invokes plan-checked `-replace` VM only.
- `Reset-CloudWorkstation`:
  - Runs `terraform plan -out=$planFile` with VM `-replace` address (or `terraform apply -replace=...` after checking plan JSON — safer two-step: generate binary plan file `tfplan`, inspect `terraform show -json tfplan` resource changes; hard-abort if any change on resource type `azurerm_managed_disk` has `delete` action; then `terraform apply tfplan` using the exact inspected saved plan so apply matches inspected plan).
  - After apply, polls readiness sentinel and runs SSH `/home` mount UUID verification against Terraform's disk resource.
- `Connect-CloudWorkstation`:
  - `-Mode Ssh` (interactive SSH), `-Mode Tunnel` (starts or reuses background `ssh -N -L 47990:127.0.0.1:47990` process with PID file in user temp dir, opens browser or prints `https://127.0.0.1:47990`), `-Mode Info` (prints public IP and Moonlight manual-connect settings — no local process spawned).
- `scripts/ws.ps1` thin wrapper dot-sources module and dispatches the positional verb with remaining args mapped explicitly (`up` → `Start-CloudWorkstation`, `down` → `Stop-CloudWorkstation`, `status` → `Get-CloudWorkstation`, `reprovision` → `Reset-CloudWorkstation`, `connect -Tunnel` → `Connect-CloudWorkstation -Mode Tunnel`, `connect` without `-Tunnel` → `Connect-CloudWorkstation -Mode Ssh`, `update-access` → `Update-CloudWorkstationAccess`). Uses cross-platform path handling (`Join-Path $HOME ...` or `$PSHOME`, never Windows-only `~` expansion assumptions inside `Join-Path`). Also verifies `/mnt` is mounted from `/dev/disk/azure/resource/part1` (by symlink, never by fstab UUID) on `up` before reporting ready.

Acceptance criteria (Phase 2):
- Full `up` → `status` → `connect` (Tunnel) → `down` → `up` → `reprovision` lifecycle works against real Azure in operator subscription.
- `/home` file marker written before `reprovision` is present after `reprovision`. Pairing with Moonlight survives `reprovision` (verified because `~/.config/sunshine` sits on `/home`).
- `ws.ps1` unit tests pass with all `az`/`terraform`/`ssh` calls mocked — zero real cloud calls in `validation.ps1 -Step Unit`.

---

### Phase 3 — Resilience, Eviction Simulation, and Maintenance

Tasks:
1. Scheduled Events listener systemd unit on VM (optional toggle, default enabled): small timer/service polling IMDS Scheduled Events (`api-version=2020-07-01`, `Metadata: true` header) for `Preempt` and writing `/var/log/ws-scheduled-events.log` + running `sync`. Must not auto-acknowledge events prematurely (acknowledging without finishing work lets Azure cut short the 30s window — per Microsoft docs warning).
2. `az vm simulate-eviction` test run against durable VM **at an agreed time with user** (never mid-session):
   - Verify `eviction_policy = Deallocate` results in `VM deallocated` state, `/home` disk still attached (attachment intact / saved-plan no-delete guard respected), `ws.ps1 up` restarts cleanly.
   - Document behavior difference if `eviction_policy = "Delete"` is ever enabled: VM and OS disk gone, `ws.ps1 status` reports absent, `ws.ps1 up` runs full `reprovision` path reattaching `/home`.
3. Add `scripts/validation.ps1` with `-Step` parameter:
   - `Unit`: Pester 5 run with code coverage on `src/AzCloudWs`, enforce coverage ≥ 85% (script computes percentage from Pester `CodeCoverage` summary or CoverageGutters/PSCodeCovJson — Pester 5 `CodeCoverage` output object `NumberOfCommandsAnalyzed`/`NumberOfCommandsExecuted` — compute ratio and throw if `< 85`).
   - `Terraform`: `terraform fmt -check -recursive`, `terraform init -backend=false` on both `infra/terraform` and `infra/probe` (or check `-get=false` cached init for offline runs), `terraform validate` on both.
   - `All`: runs `Unit` then `Terraform`.
   - Note Pester 5 authoring rules (one `BeforeAll` per `Describe`; no backtick markdown fences inside double-quoted here-strings).

Acceptance criteria (Phase 3):
- Simulated eviction test proves compute restarts and `/home` persists.
- `scripts/validation.ps1 -Step All` exits 0 with PowerShell line/command coverage > 85%.

---

### Phase 4 — Golden Image (Optional, Only If Cold Rebuild Time Is Annoying)

Trigger condition: owner confirms cloud-init rebuild time (~10–15 min) is worth optimizing after real use.
Tasks:
1. `scripts/image/New-WorkstationGoldenImage.ps1`:
   - Deallocate VM (cleanest consistent state — also guarantees `/home` can be detached without live filesystem use).
   - Verify `/home` data disk is detached from the VM **before** `waagent -deprovision+user` and Azure image capture. (Snapshot/capture of OS disk only — never capture `ws-home`.)
   - Generalize OS (`sudo waagent -deprovision+user -force` — note this destroys user SSH keys on OS disk and removes VM from cloud-init perspective on next boot, which is why `/home` must NOT be baked into OS disk).
   - Capture managed image into **Azure Compute Gallery** (`az sig create` / `az sig image-definition create` / `az sig image-version create` via Terraform `azurerm_shared_image_gallery`, `azurerm_shared_image`, `azurerm_shared_image_version` — keep image resources in Terraform state or separate `infra/image` root module; separate `infra/image` avoids coupling reusable golden image lifecycle to VM replacement).
   - Re-provision VM from gallery `image_id` via `terraform` variable `image_id` (mutually exclusive with `source_image_reference` — validated in Terraform validation blocks).
2. Verify golden-image boot cloud-init runs only lightweight first-boot configuration (re-run `/home` mount idempotently, SDDM autologin user already baked or per-user configured — **critical:** if golden image was generalized with `waagent -deprovision+user`, original user account is removed; Azure agent recreates admin user on first boot from VM `admin_username`, and `/home` mount must run before SDDM — bootstrap script handles both fresh-image and golden-image cases cleanly by keying user home creation to admin_username).
   - On `/home` reattachment to a new user identity: ensure `chown -R`? **Never** recursively `chown` an entire `/home` disk on every boot (slow on 256 GB and dangerous with permissions). Ensure `admin_username` is **fixed** in config across rebuilds so numeric UID/GID match (`passwd`/`group` or cloud-init `users` with fixed `uid` e.g. 1000 and `home: /home/<user>`) — design rule: pin `uid = 1000`, `gid = 1000` for the workstation login user so `/home` ownership is stable across OS disk rebuilds.

Acceptance criteria (Phase 4):
- Fresh rebuild from gallery image reaches ready-to-stream state in ≤ 5 minutes, `/home` mounted with correct UID ownership, pairing credentials from `/home` still work without re-pairing.

---

### Phase 5 — Documentation Finalization and Operator Handoff

Tasks:
- Update `README.md` quickstart with working `ws.ps1` commands and verified values from `probe-results.md`.
- Remove "planned" qualifiers from docs that now exist; keep exact pinned hashes for any updated driver/Sunshine/pwsh versions (recompute hashes and byte sizes from real downloads — never copy-paste unverified versions).
- Record initial Azure offer/subscription quota lessons in `config/edid/README.md` only where relevant (EDID facts) and architecture guide §7 troubleshooting from real issues encountered.

---

## 4. Test Strategy and Unit Test Plan

Unit tests live in `tests/` and **never** invoke real `az`, `terraform apply/destroy`, or SSH to real hosts. Mock boundaries:

1. `Invoke-AzCli` — mocks simulate `az vm show -d`, `az vm start` (returns capacity error strings on first N calls, succeeds on N+1), `az vm list-usage`, `az account show`.
2. `Invoke-TerraformCli` — mocks return `plan -out` success and `show -json` JSON fixtures covering:
   - benign VM replacement (`azurerm_linux_virtual_machine.vm` actions `["delete","create"]` + attachment replaced, `azurerm_managed_disk.home` action `["no-op"]`) → **allowed**;
   - plan touching `azurerm_managed_disk.home` with `"delete"` in actions → **throws and never calls apply**.
3. Filesystem-dependent pure helpers (e.g. parsing `/etc/fstab` lines, selecting connector from sample `kscreen-doctor -o` output, computing back-off delay sequences, parsing `kscreen-doctor` modes) are pure PowerShell functions tested with inline fixtures — no root access needed on local machine.
4. Pure parsing helpers for `Get-CloudWorkstation` output JSON from mocked `az vm show -d` (`powerState` values: `VM running`, `VM deallocated`, `VM stopped`, `VM starting`, absent).

Pester 5 rules to enforce in every test file:
- Exactly one `BeforeAll` per `Describe` block (put all setup/helper loading inside that block — remember `BeforeAll` runs after discovery, so test names / `-TestCases` that depend on variables must be generated in `BeforeDiscovery` or use literal names + runtime assertions inside `It`).
- Never place Markdown triple-backtick fences inside double-quoted PowerShell here-strings (`@" ... "@`) — backticks are PowerShell's escape character and silently corrupt strings. Use single-quoted here-strings `@' ... '@` for fixtures.
- Cover `Mock` call assertions (`Should -Invoke` / `Should -Not -Invoke`) proving that failed safety plans never invoke `Invoke-TerraformCli -Args apply ...` and deallocated `up` never runs Terraform apply unnecessarily.

## 5. Risks Specific to Implementation and How Plan Handles Them

| Implementation risk | Handling in plan |
|---|---|
| `pwsh` availability inside cloud-init early boot | Use pinned PowerShell `7.7.1` tarball `powershell-7.7.1-linux-x64.tar.gz` (SHA-256 `a65a8c81e51dbc4d4f492c737b0a0c635444107748bfb470b04819932dde79eb`) extracted to `/opt/microsoft/powershell/7.7.1` with `/usr/bin/pwsh` symlink and `libicu78` installed via apt, verified with `/usr/bin/pwsh -NoProfile -Command '$PSVersionTable.PSVersion'`. Avoid `apt install powershell` repo registration race with cloud-init's built-in `packages` module and `apt` lock contention. |
| `apt` lock contention during driver/DKMS/KDE install | All package operations run sequentially inside one orchestrated PowerShell script (not scattered across cloud-init `packages` + `runcmd` in parallel); script waits for `dpkg --configure -a` / apt locks before starting and disables auto-reboot of `unattended-upgrades` during install window. |
| `sudo -u user systemctl --user` failing when user session bus not yet started | Use `machinectl shell <user>@` or run with explicit `XDG_RUNTIME_DIR=/run/user/<uid>` after `loginctl enable-linger` (lingering starts user manager immediately at boot), and assert `systemctl --user is-enabled` output rather than trusting exit code alone. Also SDDM autologin starts a user session at every boot. |
| Cloud-init module ordering with SDDM autologin | Enable `sddm.service` only at the end of bootstrap (or keep masked until `/home` verified and then unmask/enable); first graphical login therefore only happens after `/home` is mounted. |
| Cross-region `/home` misuse | Module variable validation enforces disk `location` == VM `location` (disk inherits RG location so they always match in module). CLI rejects `-Region` changes on existing durable stack unless `-CrossRegionSnapshotCopy` workflow is invoked explicitly. |
