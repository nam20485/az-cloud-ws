# Handoff Prompt for New Session (VS Code in `az-cloud-ws`)

Open this folder (`~/src/github/nam20485/az-cloud-ws/`) as your workspace root in VS Code, start a new agent chat, and **copy everything below the horizontal rule** into the chat (or point the agent at `NEXT-SESSION-PROMPT.md` and tell it to follow it).

---

You are taking over the **`az-cloud-ws`** project mid-stream after the design/options stage finished in a prior session. This folder (`~/src/github/nam20485/az-cloud-ws/`) is your workspace root. Design documents are written and self-reviewed; implementation has not started yet.

## 1. Orient First (Read Before Doing Anything)

Read in this order:
1. `AGENTS.md` (project hard rules — follow them).
2. `README.md`
3. `docs/01-design.md` and `docs/02-architecture-guide.md` (authoritative specification — if you deviate, update these docs to match).
4. `docs/03-development-plan.md` (phased task order, file layout, public functions ↔ `ws.ps1` mapping, Pester rules).
5. `docs/04-setup-guide.md` (operator steps — Part A is runnable now; Part B's `ws.ps1` commands do not exist yet).

## 2. What the Owner Already Decided (Do Not Re-Open)

- **Provider**: Azure Spot VM (uses owner's existing Azure credits). Standalone `azurerm_linux_virtual_machine` — not VMSS/MIG for v1.
- **GPU family**: NVIDIA A10 `NVadsA10_v5` — explicitly chosen over AMD `NV12ads_V710_v5` because of NVENC + GRID + KDE Wayland HDR10 support. Owner also knows **AV1 is decode-only on A10**, so stream codec is **HEVC Main10 (`hevc_mode = 3`, `av1_mode = 1`)**.
- **Default size / region**: `Standard_NV12ads_A10_v5` in **`westus3` (Phoenix)** (12 vCPU, 110 GiB RAM, 8 GB VRAM, 360 GiB local temp; Spot **$0.167798/h**, OD $0.908/h). Alternatives in same region: `Standard_NV6ads_A10_v5` ($0.083899 Spot), `Standard_NV18ads_A10_v5` ($0.29568 Spot). Cross-region fallback (`westus2`/`eastus` at $0.167798) cannot share a managed `/home` disk — snapshot/copy workflow only.
- **OS / desktop**: Ubuntu **24.04 LTS** (`Canonical:ubuntu-24_04-lts:server`, Gen 2) + **KDE Plasma 6 on Wayland** (`sddm` autologin into `plasma.desktop`). Secure Boot and vTPM **off**.
- **Remote stack**: Sunshine `2026.914.233613` `.deb` on host + Moonlight Qt **6.2.0** on local Debian 13 client.
- **Storage**: 128 GiB Premium SSD OS disk + separate **256 GiB Premium SSD (P15) `/home`** disk (`prevent_destroy = true`, `delete_on_termination = false`, $34.56/mo in `westus3`). Local temp at `/mnt` is for rebuildable caches/scratch only and **never** gets a hardcoded UUID in `/etc/fstab` (use `/dev/disk/azure/resource/part1` symlink / WALinuxAgent).
- **Spot lifecycle**: `eviction_policy = "Deallocate"`, `max_bid_price = -1`. CLI verbs: `up`, `down`, `status`, `reprovision`, `connect` (`-Tunnel` for Sunshine Web UI tunnel), `update-access`, and Phase-0 `probe`. Backed by `AzCloudWs` module functions in `03-development-plan.md` (`Start-CloudWorkstation`, `Stop-CloudWorkstation`, `Get-CloudWorkstation`, `Reset-CloudWorkstation`, `Connect-CloudWorkstation`, `Update-CloudWorkstationAccess`, `Invoke-CloudWorkstationProbe`).
- **Project location**: standalone directory at `~/src/github/nam20485/az-cloud-ws/` (Option A — outside `swarm-orchestration-service`, so do not apply that repo's CI/branch/PR workflow here).
- **Scripts language**: PowerShell (`pwsh`) for scripts/CLI and guest bootstrap logic (cloud-init YAML is a thin wrapper calling `pwsh`).

## 3. Verified Facts About the Local Machine (from prior session's read-only probes — don't re-guess)

The prior session ran **directly on the owner's local machine** (this computer). Verified 2026-12-22:
- OS: Debian **13 (trixie)**, kernel `6.12.122+deb13-amd64`, `XDG_SESSION_TYPE=wayland`. `kscreen-doctor` and `kwin_wayland` exist at `/usr/bin/`. `kscreen-doctor` syntax verified: `output.<name>.mode.<W>x<H>@<fps>`, `.hdr.enable`, `.wcg.enable`.
- CPU: Intel Xeon W-2155 @ 3.30 GHz (20 threads; no iGPU).
- Two GPUs:
  - **RX 6700 XT** (`1002:73df`) at `0000:67:00.0` — `amdgpu`, `card0`, `/dev/dri/renderD128`. Mesa `mesa-va-drivers` and `mesa-vulkan-drivers` **25.0.7** already installed (`libva2`, `libvulkan1`, `vulkan-tools` present). `vainfo` CLI is **not** installed.
  - **Quadro P400** (`10de:1cb3`) at `0000:b3:00.0` — a second GPU! Client decode must be pinned to AMD (`LIBVA_DRIVER_NAME=radeonsi`, `MESA_VK_DEVICE_SELECT=1002:73df`) and native Wayland (`QT_QPA_PLATFORM=wayland`) so Moonlight doesn't use Quadro/nouveau or XWayland.
- Two monitors: both **HP OMEN 32 OLED** on `DP-2` and `DP-3`, **HDR already `enabled`**, Wide Color Gamut enabled, currently 3840×2160@240 at 1.5 scale (~446 nits peak).
- **Tools present locally**: `pwsh`, `terraform`, `python3`, `flatpak`, `curl`.
- **Not present locally yet**: `az` CLI (see `04-setup-guide.md` §4 for official installer), Moonlight client (`moonlight`/`moonlight-qt` binary and Flatpak `com.moonlight_stream.Moonlight` were not installed), `vainfo`.
- **Local Sunshine is already installed** (`/usr/bin/sunshine`) on the local host from prior owner experimentation. **Do not touch, restart, reconfigure, or uninstall the local machine's Sunshine or local display configuration.** Only read-only `kscreen-doctor -o` locally.
- Existing saved EDID: `config/edid/omen-32-oled-dp-edid.bin` (384 bytes, SHA-256 `0a3ee649ebf7a06ff524e7f86b5a965de9820f589092c414dad9caeff626d81b`). Checked: CTA-861 checksums valid, `hdr_static_metadata=True`, `colorimetry=True`, **`hdmi_forum_vsdb=False`** because it was read over DisplayPort. A real **HDMI-sourced EDID** saved at `config/edid/omen-32-oled-hdmi-edid.bin` is required for the true-HDR test — run the capture + validator in `04-setup-guide.md` §3 (it was verified against the DP EDID and works).

## 4. Hard Safety / Permission Boundaries

1. **Docs approval gate**: Ask the owner once whether they have reviewed and approve `01-design.md` and `02-architecture-guide.md` (they may already say yes when pasting this prompt — if they explicitly say "docs approved, proceed", treat spec approval as granted and proceed to implementation).
2. **Git**: this folder is **not a git repo** yet (`git init` has not been run). Do **not** run `git init`, `git add`, or `git commit` unless the owner explicitly asks.
3. **Cloud resources / money**: do **not** run `terraform apply`, `terraform destroy`, `az vm create`, or `az vm start` (creating real billable Spot VMs) without **explicit owner authorization at that step**. Read-only Azure calls (`az account show`, `az vm list-usage`, `az vm list-skus`, Retail Prices API queries) are fine once `az` is installed and logged in.
4. **Local machine safety**:
   - Never run display-mode/HDR-changing `kscreen-doctor` commands on the **local** machine (`output.*.disable`, resolution changes, etc.) — only on the remote VM over SSH. Enabling HDR locally is already active, so read-only verification suffices.
   - Never format a local disk. `mkfs` logic exists only in remote guest bootstrap and must check `blkid` for an existing filesystem before ever calling `mkfs.ext4`, and operate only on the Azure `/home` LUN0 symlink device.
   - Never overwrite `~/.ssh/az-cloud-ws_ed25519` if it already exists.
5. **`/home` durability and secrets**:
   - `azurerm_managed_disk.home` keeps `lifecycle { prevent_destroy = true }`; attachment `delete_on_termination = false`.
   - `Reset-CloudWorkstation` must generate a saved `terraform plan -out`, inspect `terraform show -json`, and **hard-abort** if any action on `azurerm_managed_disk` includes `delete`, before running `terraform apply` on that saved plan. CLI never calls un-scoped `terraform destroy` on `infra/terraform`.
   - No passwords/Sunshine admin credentials in `custom_data` or Terraform state. Sunshine Web UI (`47990`) is never opened in NSG — pair via `ssh -L 47990:127.0.0.1:47990`. Moonlight/SSH NSG rules only from operator's public IP `/32` (or explicit CIDRs), never `0.0.0.0/0`.
6. **Testing discipline**:
   - Pester 5 unit tests mock `Invoke-AzCli` / `Invoke-TerraformCli` — unit tests must never hit real Azure or real `ssh`.
   - Pester 5 traps: one `BeforeAll` per `Describe`; no Markdown backtick fences inside double-quoted here-strings `@"..."@` (use single-quoted `@'...'@` for fixtures).
   - Target `> 85%` command coverage for `src/AzCloudWs` via `scripts/validation.ps1`.
   - Never fabricate probe results, benchmark numbers, or hashes. Write measured evidence into `docs/probe-results.md`.

## 5. Pinned Values (Verified by Hashing Real Downloads — Keep Exact)

| Item | Pin |
|---|---|
| Terraform `azurerm` provider | `source = "hashicorp/azurerm"`, `version = "= 4.81.0"` (+ `.terraform.lock.hcl` kept) |
| Guest `pwsh` runtime | `7.7.1` — URL `https://github.com/PowerShell/PowerShell/releases/download/v7.7.1/powershell-7.7.1-linux-x64.tar.gz` — size `76891659` — SHA-256 `a65a8c81e51dbc4d4f492c737b0a0c635444107748bfb470b04819932dde79eb` — extract to `/opt/microsoft/powershell/7.7.1`, symlink `/usr/bin/pwsh`, install `libicu74` |
| NVIDIA GRID driver | `595.91.07` (vGPU `20.2`) — URL `https://download.microsoft.com/download/a7cb6d36-3bbc-43d6-9e88-e0842e6f9ab9/NVIDIA-Linux-x86_64-595.91.07-grid-azure.run` — size `429294357` — SHA-256 `72056e38ee17d86606ebdb97594d01cd1fe64b1fbd7e1a888634fa959529ca0a` — install `sh <file> --silent --dkms` with `build-essential`, `dkms`, `linux-headers-$(uname -r)`, `linux-headers-azure`, Secure Boot off. Do **not** use `ubuntu-drivers` CUDA packages. |
| Sunshine host `.deb` | `2026.914.233613` — URL `https://github.com/LizardByte/Sunshine/releases/download/v2026.914.233613/sunshine_2026.914.233613-1+ubuntu24.04_amd64.deb` — size `11001782` — SHA-256 `c38e9c705f650f8705f61702717e99bec34044c5028fcb8f23a08fe041292c21` — `.deb` only (AppImage/Flatpak lack KMS capture) |
| Moonlight client | Flathub `com.moonlight_stream.Moonlight` (`v6.2.0` line) — Flatpak overrides in `04-setup-guide.md` §1.1 (manifest unsets `LIBVA_DRIVER_NAME`, so verify inside sandbox with `flatpak run --command=sh ... printenv`; pass via `flatpak run --env=...` if needed) |
| `sunshine.conf` core | `encoder = nvenc`, `hevc_mode = 3`, `av1_mode = 1`, `capture = kms` (verify/set `cap_sys_admin+p` on `readlink -f` binary) or `kwin` fallback, `nvenc_preset = 4`, `nvenc_twopass = quarter_res`, `nvenc_spatial_aq = enabled`, `global_prep_cmd = []` unless HDR prep verified exit-0 |

## 6. Known Technical Constraints Already Baked Into Design

- **4K@120 true HDR is not possible headless on NVIDIA** (needs HDMI 2.1 FRL / SCDC handshake with a physical sink; modes above ~600 MHz TMDS pixel clock prune to 4K60). Primary target is **3840×2160@60 HDR10**; **`2560×1440@120` HDR10** is tested as an optional probe profile.
- **True HDR EDID connector requirements** (proven on physical NVIDIA; must be verified on Azure A10 vGPU slice): connector must be **HDMI** (e.g. `HDMI-A-1` — DP connector rejected HDR on tested NVIDIA driver) and EDID must be a real monitor dump with HDR Static Metadata, HDMI Forum VSDB (`c45d37`), and BT.2020 colorimetry. Kernel args need both `drm.edid_firmware=<conn>:edid/ws-monitor-edid.bin` **and** `video=<conn>:e` (NVIDIA ignores `drm.edid_firmware` alone) plus `nvidia-drm.modeset=1`, with EDID file verified inside initramfs via `lsinitramfs` before reboot. Session HDR toggle: `kscreen-doctor output.<conn>.mode.3840x2160@60 output.<conn>.hdr.enable output.<conn>.wcg.enable` in one atomic call. Stream verification ground truth: Sunshine log showing HEVC NVENC + `10-bit` color depth + HDR PQ color coding, not just visual impression.
- **Deterministic `hdr_mode` fallback**: `Auto` uses `Hdr10` only if probe passes T2+T3; otherwise sets `Sdr10Bit` (HEVC Main10 SDR if client negotiates it, else high-bitrate HEVC SDR via `hevc_nvenc` — never claim 10-bit if pipeline is 8-bit).
- **Moonlight client HDR on KDE Wayland**: Moonlight does not reliably switch local monitor HDR on by itself (`moonlight-qt#1577`) — local HDR is already enabled on owner's monitors; local `47990` stays behind SSH tunnel; quit streams with `Ctrl+Alt+Shift+Q` (minimizing keeps sending Azure egress GBs — egress after first 100 GB/mo on Internet routing is $0.08/GB).
- **Spot eviction simulation**: `az vm simulate-eviction` causes a real eviction of the VM (with `Deallocate` policy it deallocates it). Only run at an owner-approved moment, never mid-work.

## 7. What to Do Next in This Session

1. Check current state first (cheap local checks):
   - `Test-Path config/edid/omen-32-oled-hdmi-edid.bin` — has HDMI EDID been captured yet?
   - `Get-Command az, moonlight, vainfo, flatpak -ErrorAction SilentlyContinue` — what's been installed since handoff?
   - `az account show` (if `az` exists and logged in) — which subscription / offer / quota.
2. Ask the owner concisely which track to start (or follow their message if they already specified it):
   - **Track 1 — Local/client prep (Part A of `04-setup-guide.md`)**: install Moonlight Flatpak + overrides (do not touch local Sunshine or local display modes), optionally install `vainfo` (ask before `sudo apt install`), verify HEVC Main10 VLD on `renderD128`, install `az` CLI on Debian 13 (download script, let user run `az login` themselves so browser/device code is theirs), run read-only quota checks in `westus3`, guide HDMI EDID capture.
   - **Track 2 — Phase 0 probe code**: write client helper scripts (`scripts/client/*`), `infra/probe/` Terraform root module (disposable probe RG, no `/home` disk), and `Invoke-CloudWorkstationProbe` + minimal Pester tests following `03-development-plan.md` layout. When code is ready and owner confirms `az` login + quota (`westus3` family & Spot quota ≥ 12 vCPU) and explicitly authorizes creating probe VMs, deploy the disposable probe (`Standard_NV12ads_A10_v5` or cheaper `NV6ads` for T1 basics then `NV12ads` for target SKU), execute T1–T5 matrix and `az vm simulate-eviction` test, record all real outputs into `docs/probe-results.md`, then destroy the probe RG and verify deletion.
   - **Track 3 — Full implementation**: once Phase 0 results exist (or owner explicitly directs building durable module in parallel while probe runs), implement Phase 1 Terraform module + cloud-init bootstrap scripts, Phase 2 `AzCloudWs` module + `scripts/ws.ps1`, Phase 3 resilience + `scripts/validation.ps1` with Pester >85% coverage and `terraform fmt -check`/`validate` — all offline unit-tested first, with live durable VM deployment gated on explicit owner authorization.
3. Keep `README.md` and docs updated as phases complete; never leave docs describing planned commands as if they already existed once written (and never leave docs claiming scripts exist before they do).

Start by doing the local state checks in step 1 (all read-only / non-mutating), then report what is already done vs pending and ask the one focused question needed to begin.
