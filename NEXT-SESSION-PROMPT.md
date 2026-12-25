# Handoff Prompt for New Session (VS Code in `az-cloud-ws`)

Open this folder (`~/src/github/nam20485/az-cloud-ws/`) as your workspace root in VS Code, start a new agent chat, and **copy everything below the horizontal rule** into the chat (or point the agent at `NEXT-SESSION-PROMPT.md` and tell it to follow it).

---

## 0. Latest Status (2026-12-25, AMD V710 probe rejected)

- **The AMD V710 / Hermes probe failed the sustained-60-FPS gate.** The eastus VM paired and streamed 2560×2160@60 SDR with host-confirmed zero-copy DMA-BUF capture and VAAPI HEVC, but its 2-minute-28-second client summary measured **13.56 incoming/decode/render FPS**, 5.9 ms host processing, 0.66 ms decode, 0.00% network/jitter loss, and 68 ms average network latency. The stream was 8-bit HEVC Main/NV12 SDR. The VM is **deallocated**; no persistent `/home` disk was created. Do not repeat this configuration without a new explanation for its host-side frame pacing.
- **The follow-up hardware-rendering gate passed.** KWin used only connected `Virtual-1` as primary and Wayland EGL reported **AMD Radeon PRO V710**, with no software-fallback messages after a KWin restart. The working configuration uses `initial_enabled=1`, a udev `/dev/amd-v710-render` alias, `KWIN_RENDER_NODES=/dev/amd-v710-render`, and `KWIN_DRM_DEVICES=/dev/amd-v710-render:/dev/dri/by-path/platform-hermes-kms.0-card`. Hermes was masked for this check, then unmasked and left enabled but inactive.
- **Full SDR and HDR acceptance passed.** SDR measured **59.71 incoming/decode FPS and 59.70 render FPS** with 0.00% network loss. HEVC Main10 HDR measured **59.69 incoming/decode FPS and 59.60 render FPS**, with 0.00% network loss and 0.14% jitter loss. Live HDR overlay showed **60.36 FPS**. The approved production specification is `docs/superpowers/specs/2026-12-25-amd-v710-production-design.md`; the VM is deallocated.
- **Hermes failed the reduced-resolution SDR fallback.** At 2560×2160@60 with `--no-hdr`, capture remained AR24 CPU-copy and the 2-minute-13-second client summary showed **13.56 incoming/decode/render FPS**, 22.4 ms average host processing, 0.00% network/jitter loss, and 73 ms average network latency. The owner requires GPU rendering/capture and rejects 13–18 FPS, so this path is excluded even without HDR.
- `AGENTS.md` now includes the corrected Azure tooling, Pay-As-You-Go subscription state, and current GCP/Hermes/Punktfunk context. Changes remain uncommitted.
- **Punktfunk 0.49.0 + patched gamescope `3.17.0.pfhdr45-1` passed the HDR game probe.** `vkcube (test)` ran at 3840×2160@60 with HEVC Main10 and zero-copy P010 BT.2020/PQ capture. A 30-second host recording measured 60.006 FPS with zero dropped or repeated frames. The 4-minute-50-second Moonlight summary measured 60.00 incoming/decode FPS, 59.96 render FPS, 0.00% network drops, 0.03% jitter loss, and 73 ms average network latency.
- **Full HDR desktop acceptance remains open.** Punktfunk's KWin `Desktop` route negotiated 4K60 HEVC 8-bit SDR. HDR required the dedicated headless gamescope game session. Actual capture was planar P010, not packed AR30/AB30/XR30.
- Pairing initially failed because Moonlight cached the previous Sunshine UUID and certificate for the same IP (`Found unexpected PC`). An isolated portable Moonlight profile fixed it; Moonlight generated the PIN and `punktfunk-host ctl pin` completed pairing. `moonlight list` then returned `Desktop` and `vkcube (test)`.
- `PUNKTFUNK_GAMESTREAM=1` is in `~/.config/punktfunk/host.env`. Hermes is disabled to avoid GameStream port conflicts.
- Earlier Hermes work proved a usable 4K60 HDR/PQ desktop, but capture remained **8-bit AR24 CPU copy** at about 13.5 FPS and 40 ms host processing per frame. The official `hermes-kms-compositor_0.5.0-1_amd64.deb` SHA-256 is `ed43645f69e192606c25be0f11b003bc80a6c8c8d13534756a47037df5c0e399`.
- On-demand L4 creation failed from stockouts in `us-central1-a` and all three `us-west1` zones. `az-cloud-ws-probe-hermes-east1c` was later created successfully from the original Hermes disk after `advice.capacity` recommended that zone.
- All three VMs are `TERMINATED` and cloud compute is stopped. The two original disks remain, plus `az-cloud-ws-probe-hermes-west1b`, `az-cloud-ws-probe-hermes-east1c`, and snapshot `az-cloud-ws-probe-hermes-west1b-seed`. Estimated disk cost is **$54.40/month**, plus snapshot storage. Deleting these auxiliary resources requires owner approval.
- Next work: choose and probe a path that supplies a **usable full desktop** with 10-bit GPU capture at sustained 60 FPS. Do not repeat the already-successful Punktfunk `vkcube` test or mistake its game-only result for desktop acceptance.

You are taking over the **`az-cloud-ws`** project mid-stream after the design/options stage finished in a prior session. This folder (`~/src/github/nam20485/az-cloud-ws/`) is your workspace root. Design documents are written and self-reviewed; implementation has not started yet.

## 1. Orient First (Read Before Doing Anything)

Read in this order:
1. `AGENTS.md` (project hard rules — follow them).
2. `README.md`
3. `docs/01-design.md` and `docs/02-architecture-guide.md` (authoritative specification — if you deviate, update these docs to match).
4. `docs/03-development-plan.md` (phased task order, file layout, public functions ↔ `ws.ps1` mapping, Pester rules).
5. `docs/04-setup-guide.md` (operator steps — Part A is runnable now; Part B's `ws.ps1` commands do not exist yet).

## 2. What the Owner Already Decided (Do Not Re-Open)

- **Provider**: Azure Spot standalone `azurerm_linux_virtual_machine`, not VMSS/MIG for v1.
- **GPU family**: AMD Radeon PRO V710 `NV12ads_V710_v5`, selected after its measured 2560×2160@60 SDR and HEVC Main10 HDR probes passed with AMD composition, zero-copy capture, and VAAPI encoding.
- **Default size / region**: `Standard_NV12ads_V710_v5` in **eastus** (12 vCPU, 64 GiB RAM, 12 GB VRAM, 768 GiB local NVMe). Do not substitute the earlier A10/westus3 configuration.
- **OS / desktop**: Ubuntu **26.04** + KDE Plasma Wayland with SDDM autologin. Secure Boot and vTPM **off**.
- **Remote stack**: Hermes 0.8.1 + Hermes-KMS 0.5.0 on host + native Moonlight Qt **6.2.0** on local Debian 13. **Never use Flatpaks or Snaps anywhere.**
- **Storage**: **128 GiB persistent Premium SSD v2 OS** ($128.12/month) + **512 GiB persistent Premium SSD v2 `/home`** ($158.95/month), each at 22,800 IOPS / 540 MB/s. Keep `prevent_destroy = true` and `delete_on_termination = false` on `/home`. Local NVMe is disposable `/mnt/scratch` only and is never used for `/home`, credentials, or pairing state. Ephemeral OS is rejected because stop-deallocate is unsupported.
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
- **Tools present locally**: `pwsh`, `terraform`, `python3`, `curl`, `git`, `libfuse2t64`, plus `azd` (`/usr/local/bin/azd`, logged in as `nmiller217@gmail.com`) and `azmcp` (`~/.local/bin/azmcp`, symlink into VS Code Insiders extension). Project `AGENTS.md` documents both, including `AZURE_TOKEN_CREDENTIALS=AzureDeveloperCliCredential` env needed for `azmcp` (stored in `~/.config/environment.d/60-azure.conf`).
- **Installed user-locally since handoff**: Azure CLI **2.94.1** at `~/bin/az` (Python venv in `~/lib/azure-cli`; device-code login was started but expired before confirmation) and `vainfo` **2.22.0** at `~/.local/bin/vainfo`. RX 6700 XT HEVC Main and Main10 `VAEntrypointVLD` hardware decode verified on `/dev/dri/renderD128`.
- **Moonlight 6.2.0 installed**: native binary at `~/.local/lib/moonlight-qt/moonlight`, launched by executable PowerShell wrapper `~/.local/bin/moonlight`. The wrapper selects strict Wayland, AMD VAAPI, user-local Debian dependencies in `~/.local/opt/moonlight-deps`, and Mesa **26.1.6** RADV from `~/.local/opt/mesa-hdr`. Verified `libqwayland-generic.so`, AMD Vulkan device selection, VAAPI accelerated rendering, and successful HDR10 capability detection. System Mesa **25.0.7** was too old for Vulkan HDR WSI; the newer driver came from `trixie-backports`. **No Flatpak/Snap.**
- **Local Sunshine is already installed** (`/usr/bin/sunshine`) on the local host from prior owner experimentation. **Do not touch, restart, reconfigure, or uninstall the local machine's Sunshine or local display configuration.** Only read-only `kscreen-doctor -o` locally.
- Existing saved EDID: `config/edid/omen-32-oled-dp-edid.bin` (384 bytes, SHA-256 `0a3ee649ebf7a06ff524e7f86b5a965de9820f589092c414dad9caeff626d81b`). Checked: CTA-861 checksums valid, `hdr_static_metadata=True`, `colorimetry=True`, **`hdmi_forum_vsdb=False`** because it was read over DisplayPort. A real **HDMI-sourced EDID** saved at `config/edid/omen-32-oled-hdmi-edid.bin` is required for the true-HDR test — run the capture + validator in `04-setup-guide.md` §3 (it was verified against the DP EDID and works).

## 4. Hard Safety / Permission Boundaries

1. **Docs approval gate**: Ask the owner once whether they have reviewed and approve `01-design.md` and `02-architecture-guide.md` (they may already say yes when pasting this prompt — if they explicitly say "docs approved, proceed", treat spec approval as granted and proceed to implementation).
2. **Git**: this folder **is now a git repo** (branch `main` tracking `origin/main`, initialized after the original handoff was written). Do **not** run `git init`, `git add`, or `git commit` or push unless the owner explicitly asks.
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
| Moonlight client (native source build — NO Flatpak/Snap) | Git `https://github.com/moonlight-stream/moonlight-qt.git`, tag `v6.2.0` → commit `de2467e433821664cdd2224aad8c89a625be1ad9` (verified via GitHub API; checkout exact commit + `git submodule update --init --recursive`). Build with system `qmake6 moonlight-qt.pro "CONFIG+=release"` + `make -j$(nproc) release` on Debian 13 Qt `6.8.2`, install to `~/.local/bin/moonlight` (no sudo install needed). Launch strict `QT_QPA_PLATFORM=wayland` (no `;xcb` fallback) + `LIBVA_DRIVER_NAME=radeonsi` + `MESA_VK_DEVICE_SELECT=1002:73df`. Full steps in `04-setup-guide.md` §1.1. |
| `sunshine.conf` core | `encoder = nvenc`, `hevc_mode = 3`, `av1_mode = 1`, `capture = kms` (verify/set `cap_sys_admin+p` on `readlink -f` binary) or `kwin` fallback, `nvenc_preset = 4`, `nvenc_twopass = quarter_res`, `nvenc_spatial_aq = enabled`, `global_prep_cmd = []` unless HDR prep verified exit-0 |

## 6. Known Technical Constraints Already Baked Into Design

- **4K@120 true HDR is not possible headless on NVIDIA** (needs HDMI 2.1 FRL / SCDC handshake with a physical sink; modes above ~600 MHz TMDS pixel clock prune to 4K60). Primary target is **3840×2160@60 HDR10**; **`2560×1440@120` HDR10** is tested as an optional probe profile.
- **True HDR EDID connector requirements** (proven on physical NVIDIA; must be verified on Azure A10 vGPU slice): connector must be **HDMI** (e.g. `HDMI-A-1` — DP connector rejected HDR on tested NVIDIA driver) and EDID must be a real monitor dump with HDR Static Metadata, HDMI Forum VSDB (`c45d37`), and BT.2020 colorimetry. Kernel args need both `drm.edid_firmware=<conn>:edid/ws-monitor-edid.bin` **and** `video=<conn>:e` (NVIDIA ignores `drm.edid_firmware` alone) plus `nvidia-drm.modeset=1`, with EDID file verified inside initramfs via `lsinitramfs` before reboot. Session HDR toggle: `kscreen-doctor output.<conn>.mode.3840x2160@60 output.<conn>.hdr.enable output.<conn>.wcg.enable` in one atomic call. Stream verification ground truth: Sunshine log showing HEVC NVENC + `10-bit` color depth + HDR PQ color coding, not just visual impression.
- **Deterministic `hdr_mode` fallback**: `Auto` uses `Hdr10` only if probe passes T2+T3; otherwise sets `Sdr10Bit` (HEVC Main10 SDR if client negotiates it, else high-bitrate HEVC SDR via `hevc_nvenc` — never claim 10-bit if pipeline is 8-bit).
- **Moonlight client HDR on KDE Wayland**: Moonlight does not reliably switch local monitor HDR on by itself (`moonlight-qt#1577`) — local HDR is already enabled on owner's monitors; local `47990` stays behind SSH tunnel; quit streams with `Ctrl+Alt+Shift+Q` (minimizing keeps sending Azure egress GBs — egress after first 100 GB/mo on Internet routing is $0.08/GB).
- **Spot eviction simulation**: `az vm simulate-eviction` causes a real eviction of the VM (with `Deallocate` policy it deallocates it). Only run at an owner-approved moment, never mid-work.

## 7. Provider Fallback Research (2026-12-24)

- **Azure:** every unrestricted A10-v5 region reports **0 A10-family vCPUs**; Spot `lowPriorityCores` is 3. `NCadsA10_v4` (full 24 GB A10) is technically suitable but is restricted for this subscription. AMD `NVadsV710_v5` is excluded for the Wayland/HDR requirement. `NCasT4_v3` is a valid T4 fallback, but `AustraliaCentral2` does not expose compute quota to this subscription.
- **AWS recommended fallback:** `g4dn.xlarge` (4 vCPU, 16 GiB RAM, full NVIDIA T4 16 GB, 125 GB local NVMe) explicitly targets remote graphics workstations/game streaming and supports RTX Virtual Workstation + NVENC. `us-west-2` Spot price observed **$0.2253/h** (3 AZs), on-demand **$0.5260/h**. AWS **G and VT on-demand and Spot vCPU quotas** must be checked/increased first; new accounts commonly start at 0.
- **AWS newer/faster option:** `g6.xlarge` (4 vCPU, 16 GiB RAM, full NVIDIA L4 24 GB, 250 GB local NVMe) includes enterprise/GRID drivers, two NVENC encoders, and AV1 hardware encode. `us-west-2` Spot price observed **$0.5590/h** (4 AZs), on-demand **$0.8048/h**. Same G/VT quota gate.
- **GCP alternative:** `g2-standard-4` (4 vCPU, 16 GiB RAM, NVIDIA L4 24 GB). Spot VMs support GPUs and stop/delete preemption with up to 30 seconds notice. GCP requires standard GPU quota plus optionally preemptible GPU quota; new projects commonly start at 0. Indicative on-demand price seen **~$0.71/h**; Spot price is variable and was not independently verified. GCP `N1 + T4` is a cheaper alternative but requires a separate display-driver probe.
- **GCP setup verified:** `gcloud` **596.0.1** is installed and authenticated as `nmiller@intel-agency.com`, project **`gemini-code-assist-proj-503303`**, billing enabled. Global GPU quota **GPUS_ALL_REGIONS = 1**; regional **NVIDIA_L4_GPUS = 1** in `us-west1`, `us-west2`, `us-west4` and **3** in `us-central1`; `PREEMPTIBLE_NVIDIA_L4_GPUS = 1` in each region (3 in `us-central1`). `g2-standard-4` is available in `us-west1-a/b/c`; Ubuntu 24.04 image `ubuntu-2404-noble-amd64-v20261222` is READY. Cloud Quotas API currently returns **`cloudquotas.quotas.get` PERMISSION_DENIED** for this account; that only affects `gcloud quotas preferences` increase requests, not Compute Engine quota reads or provisioning. If needed, grant `roles/cloudquotas.admin` to the active account after owner approval.
- **Secondary providers:** RunPod/Vast.ai were not selected because their container-oriented instances do not provide a clean full-VM systemd/DRM/KMS path for this workstation. Lambda is mostly on-demand, so it does not meet the Spot objective.
- **Deployment rule:** every provider still needs the T1–T5 hardware/HDR probe. GPU model alone does not prove Wayland/HDR or headless EDID behavior.

## 8. Windows L4/Parsec Probe Result (2026-12-24)

- Probe `az-cloud-ws-probe-vws` (`g2-standard-12`, NVIDIA L4 24 GB, Windows Server 2022, `europe-west3-a`) is **TERMINATED** with its boot disk preserved. Temporary WinRM firewall access was removed.
- The stock NVIDIA VGX monitor used a 128-byte EDID and 16:10 modes. Applying `config/edid/omen-32-oled-dp-edid.bin` through its Windows `EDID_OVERRIDE` made the display identify as OMEN 32 OLED and enabled **3840×2160**. Parsec host settings explicitly pin `server_resolution_x=3840` and `server_resolution_y=2160`.
- Debian client `~/.parsec/config.json` needed `client_decoder_10bit = true`. Parsec then reported **Software H.265 / Full Range / 10-bit**; AMD hardware 10-bit decode is not validated by Parsec and fell back to software. Network RTT was approximately **150 ms**.
- Windows interactive-session `DisplayConfigGetDeviceInfo` returned **`advancedColorSupported = false`, 8 bpc** even with the OMEN HDR/PQ EDID. Parsec's current official documentation also explicitly states **Parsec does not support HDR**. The Windows Server 2022 + Parsec HDR path is ruled out; do not repeat it.
- Next display-path candidates are **Linux EVDI + KDE + Sunshine** (NVIDIA compatibility still unverified) or a different Windows/OS + Sunshine probe. `krfb-virtualmonitor` does not support HDR; `sunshine-vdisplay` requires a spare physical connector that the earlier Linux L4 probe did not expose.

## 9. What to Do Next in This Session

1. Check current state first (cheap local checks):
   - `Test-Path config/edid/omen-32-oled-hdmi-edid.bin` — has HDMI EDID been captured yet?
   - `Get-Command az, moonlight, vainfo, azd, azmcp -ErrorAction SilentlyContinue` — what's been installed since handoff? (Never install Flatpak or Snap.)
   - `az account show` (if `az` exists and logged in) — which subscription / offer / quota.
2. Subscription policies now report `quotaId = PayAsYouGo_2014-09-01` and `spendingLimit = Off`. The `westus3` A10 family quota remains **0 vCPUs**; all three target A10 SKUs appear with no SKU restrictions. Latest family request **`d7c1fe39-2d43-44d0-a86b-1c3b6daa6704`** failed with **`QuotaNotAvailableForResource`**, so GPU family access requires a support exception. The Spot quota is `lowPriorityCores` (`Total Regional Low-priority vCPUs`), currently **3 vCPUs**. Its 24-vCPU request was rate-limited with `RequestThrottled`, and a later retry was still throttled. Support ticket API operation **`7aa6e76b-eed8-46d2-84aa-ba1127c30fb3`** failed with **`InvalidSupportPlan`** because the API-visible support plan is Free. Owner-created support ticket **`2612240010002094`** is **Open**, but targets **NCads A10 v4 Series** instead of the preferred NVads A10 v5 Series and needs correction. Gate 0B remains open.
3. Ask the owner concisely which track to start (or follow their message if they already specified it):
   - **Track 1 — Local/client prep (Part A of `04-setup-guide.md`)**: build and install native Moonlight Qt 6.2.0 from pinned commit with system Qt 6 Wayland (no Flatpak/Snap/AppImage-XWayland; ask before `sudo apt install` / `sudo install`), verify strict `QT_QPA_PLATFORM=wayland` (`libqwayland.so`, not XCB), install `vainfo` (ask before `sudo apt install`), verify HEVC Main10 VLD on `renderD128`, install `az` CLI on Debian 13 (download script, let user run `az login` themselves so browser/device code is theirs; `azd` login already exists and `azd auth token` works), run read-only quota checks in `westus3`, guide HDMI EDID capture (do not touch local Sunshine or local display modes).
   - **Track 2 — Phase 0 probe code**: write client helper scripts (`scripts/client/*`), `infra/probe/` Terraform root module (disposable probe RG, no `/home` disk), and `Invoke-CloudWorkstationProbe` + minimal Pester tests following `03-development-plan.md` layout. When code is ready and owner confirms `az` login + quota (`westus3` family & Spot quota ≥ 12 vCPU) and explicitly authorizes creating probe VMs, deploy the disposable probe (`Standard_NV12ads_A10_v5` or cheaper `NV6ads` for T1 basics then `NV12ads` for target SKU), execute T1–T5 matrix and `az vm simulate-eviction` test, record all real outputs into `docs/probe-results.md`, then destroy the probe RG and verify deletion.
   - **Track 3 — Full implementation**: once Phase 0 results exist (or owner explicitly directs building durable module in parallel while probe runs), implement Phase 1 Terraform module + cloud-init bootstrap scripts, Phase 2 `AzCloudWs` module + `scripts/ws.ps1`, Phase 3 resilience + `scripts/validation.ps1` with Pester >85% coverage and `terraform fmt -check`/`validate` — all offline unit-tested first, with live durable VM deployment gated on explicit owner authorization.
4. Keep `README.md` and docs updated as phases complete; never leave docs describing planned commands as if they already existed once written (and never leave docs claiming scripts exist before they do).

Start by doing the local state checks in step 1 (all read-only / non-mutating), then report what is already done vs pending and ask the one focused question needed to begin.
