# AGENTS.md — az-cloud-ws

## Project Purpose

Provision and operate a single-user Azure Spot GPU development workstation. The approved production target is eastus `Standard_NV12ads_V710_v5` (Ubuntu 26.04 + KDE Plasma Wayland, AMD Radeon PRO V710, Hermes 0.8.1 / Hermes-KMS 0.5.0, Moonlight 2560×2160@60 HEVC Main10 HDR). The OS uses a persistent 1 TiB Premium SSD P30 disk, and `/home` uses a persistent 512 GiB Premium SSD v2 disk. Local NVMe is disposable scratch only. The operator's local client is Debian 13 Plasma Wayland with AMD RX 6700 XT (`1002:73df`) and dual HP OMEN Transcend 32 OLED monitors (HDR-capable).

## Production State (verified 2026-12-25)

- `wsprod-vm` in `rg-wsprod` is deployed, accepted, and deallocated. Its static public IP is `40.87.20.237`.
- The final continuous-motion 2560×2160@60 HEVC Main10 HDR stream measured 60.00 incoming/decode FPS and 59.89 render FPS with zero-copy GPU capture and AMD hardware decode. Pairing and `/home` survived reprovisioning and deallocate/start verification.
- Baseline resources are `ws-os-baseline-v1`, `ws-home-baseline-v1`, and Compute Gallery image `wsprod_recovery/ubuntu26-v710-v1` version `1.0.0`. The `/home` snapshot is incremental and reached 100% background copy.
- Keep the VM, both active disks, both snapshots, and the gallery image unless the owner explicitly authorizes a lifecycle change. Optional rollback disks are disabled by default and create new disks when enabled.
- Validation passes 46/46 Pester tests with 96.67% coverage of 90 PowerShell commands. Measured evidence is in `docs/probe-results.md`.

## Conventions and Hard Rules

- Never use **Flatpak** or **Snap** packages or sandboxes anywhere in this project (local client, remote VM, scripts, docs, or tests). Install host-native packages (`.deb`/`apt`) or verified official standalone binaries (e.g. AppImage or upstream tarball).
- Write scripts and the operator CLI in **cross-platform PowerShell (`pwsh`)**, using approved PowerShell verbs for functions (`Start-CloudWorkstation`, `Stop-CloudWorkstation`, `Get-CloudWorkstation`, `Reset-CloudWorkstation`, `Connect-CloudWorkstation`). Cloud-init's YAML wrapper may be minimal shell only to invoke `pwsh` or the installer `.run` binary.
- Never destroy, overwrite, or reformat the `/home` managed disk during normal operations or re-provisioning. Keep `lifecycle { prevent_destroy = true }` on `azurerm_managed_disk.home` and require the saved-plan no-delete guard on every reprovision; `azurerm` 4.81.0 has no `delete_on_termination` attachment argument. Never run un-scoped `terraform destroy` for routine teardown.
- Pin external installers by version URL and SHA-256. Never switch the NVIDIA driver to `ubuntu-drivers` CUDA packages on Azure vGPU; use only the Azure-supported GRID driver for `NVadsA10_v5` with Secure Boot and vTPM disabled.
- Never place passwords, API keys, or Sunshine admin credentials in cloud-init `custom_data` or Terraform state. Sunshine's web admin is created interactively by the operator via an SSH local port forward to `127.0.0.1:47990`.
- Tests use Pester 5. Respect Pester 5 traps: one `BeforeAll` per `Describe` block, and no Markdown backtick fences inside double-quoted PowerShell here-strings. Target `> 85%` code coverage for PowerShell functions.
- Do not commit to git or push unless the user explicitly asks. Cloud resource creation, modification, deletion, startup/shutdown, and Spot eviction are owner-gated; perform only the specific operations the owner authorizes.
- Consult `docs/01-design.md` and `docs/02-architecture-guide.md` before modifying behavior; update them and `docs/03-development-plan.md` when design decisions change.

## Local Azure Tooling (Operator Machine)

Azure CLI (`az`) **2.94.1** is installed user-locally at `~/bin/az` (Python venv at `~/lib/azure-cli`). Its cached login required renewal when checked on 2026-12-24; run `az account show` before other Azure CLI operations and let the owner complete `az login` when required. `azd` is authenticated as `nmiller217@gmail.com`, and `azmcp` is configured to use `azd`'s credential. The subscription is **Pay-As-You-Go** (`16b01b89-c64e-4261-8a5c-42b5e6786cc8`, tenant `02728de0-6dff-4b1e-a23f-08aa712967ea`); subscription policies most recently reported `quotaId = PayAsYouGo_2014-09-01` and `spendingLimit = Off`.

- **`azd`** (`/usr/local/bin/azd`, v1.41.0): Azure Developer CLI. Signed in via `azd auth login`; `azd auth status` and `azd auth token --scope https://management.azure.com/.default` work.
- **`azmcp`** (`~/.local/bin/azmcp`): Azure MCP Server CLI (`4.0.0-beta.14`, symlinked into `~/.local/bin` from the VS Code Insiders `ms-azuretools.vscode-azure-mcp-server` extension). Covers 472 tools across 67 namespaces (`compute`, `group`, `storage`, `quota`, `pricing`, `monitor`, `azureterraform`, `bicepschema`, etc.).
  - Discover commands and parameters without calling Azure using `azmcp tools list` or `<command> --learn` (e.g. `azmcp compute vm list --learn`).
  - Execute directly from shell: `azmcp group list`, `azmcp compute vm list --resource-group <rg>`.
  - For native MCP tools it can also be run as `azmcp server start` (supports `--read-only`, `--namespace`, `--mode`).

### Auth environment for `azmcp`

`azmcp` defaults to a cached VS Code credential in the wrong tenant and returns 0 subscriptions unless pinned to `azd`'s credential. The required variables live in `~/.config/environment.d/60-azure.conf` (loaded session-wide by `systemd --user` / Plasma):

- `AZURE_TOKEN_CREDENTIALS=AzureDeveloperCliCredential`
- `AZURE_TENANT_ID=02728de0-6dff-4b1e-a23f-08aa712967ea`
- `AZURE_SUBSCRIPTION_ID=16b01b89-c64e-4261-8a5c-42b5e6786cc8`

Non-interactive agent shells (e.g. the Bash tool) do **not** source `~/.bashrc` or `environment.d` automatically. Prefix `azmcp` calls with:

```bash
set -a; source ~/.config/environment.d/60-azure.conf; set +a
azmcp subscription list
```

### Guardrails for `azmcp` / `azd`

- Default to read-only commands (`list`, `get`, `--learn`, best-practice lookups). Resource creation, modification, deletion, startup/shutdown, and Spot evictions remain owner-gated per the rules above.
- This subscription is **Pay-As-You-Go** with its spending limit off. At the last verified check, `westus3` `NVadsA10_v5` family quota was **0 vCPUs** and regional Spot quota was **3 vCPUs**. Re-run read-only quota checks before provisioning; see `NEXT-SESSION-PROMPT.md` for the quota/support history.

## Local GCP Tooling and Hermes Probe

- `gcloud` **596.0.1** is authenticated as `nmiller@intel-agency.com` to project `gemini-code-assist-proj-503303`, with billing enabled. Use the same owner-approval gates for GCP operations as for Azure.
- Original Spot probes are preserved in `us-central1-a`: `az-cloud-ws-probe-hermes` (Ubuntu 26.04, NVIDIA L4, Hermes 0.8.1 and Hermes-KMS 0.5.0, 64 GiB `pd-ssd`) and `az-cloud-ws-probe-evdi-d13` (Debian 13 Plasma 6, 128 GiB `pd-ssd`). Replacement `az-cloud-ws-probe-hermes-east1c` is stopped in `us-east1-c` (last IP `34.139.188.6`). Also present are unused `az-cloud-ws-probe-hermes-west1b` and global snapshot `az-cloud-ws-probe-hermes-west1b-seed`. Estimated disk cost is $54.40/month plus snapshot storage. Check live state with `gcloud compute instances list` before operating them; auxiliary deletion is owner-gated.
- EVDI 1.15.1 exposed a virtual DRM/KMS connector and the OMEN EDID, but KWin marked it HDR/WCG incapable. The Windows Server 2022 + Parsec path is also excluded because Parsec does not support HDR.
- Hermes-KMS enabled 3840×2160@60 with HDR and wide color gamut in KWin. Stock Sunshine negotiated HDR10/PQ but produced black frames with DMA-BUF import error `0x0502` at `graphics.cpp:794`; do not repeat that stock-Sunshine/Hermes-KMS combination.
- On the Ubuntu 26.04 Hermes probe, use `systemctl restart az-cloud-ws-hermes` and verify exactly one Hermes instance is active. Expected listeners are TCP 47984, 47989, 47990, and 48010. Do not launch a second Hermes binary.
- Pair Moonlight through an SSH tunnel to `https://127.0.0.1:47990`. Keep port 47990 closed to the internet. The end-to-end acceptance test is a usable 3840×2160@60 HEVC HDR desktop plus Hermes logs showing Main10, Rec.2020 + SMPTE ST 2084 PQ, and no DMA-BUF/OpenGL import errors.
- The system unit must set `QT_QPA_PLATFORM=wayland`, `XDG_CURRENT_DESKTOP=KDE`, and `XDG_SESSION_DESKTOP=KDE`. Keep the user-level `az-cloud-ws-hermes.service` disabled to prevent duplicate Hermes processes. Keep `~/.config` owned by the desktop user, and force **Create a Virtual Display** for the `Desktop` app.
- Ten-bit KWin capture requires the official `hermes-kms-compositor_0.5.0-1_amd64.deb` package (SHA-256 `ed43645f69e192606c25be0f11b003bc80a6c8c8d13534756a47037df5c0e399`) and `~/.config/hermes-kms/kwin-session` with `enabled` as its first line. The 2026-12-24 probe achieved 4K60 HDR/PQ with a usable desktop, but capture remained 8-bit AR24 CPU copy at about 13.5 FPS. Before implementation, verify a sustained 60 FPS AR30/AB30/XR30 scanout; codec negotiation alone is insufficient.
- Host render access requires `hermes-kms-seatd_0.5.0-1_all.deb` (SHA-256 `1e2a03c176b940e115db318a464894cabad70a24b6781f4fb2560e13cdb7859c`). Its ACL helper may reset `/dev/dri/renderD128` to a read-only mask at boot; verify direct read/write access. Do not hardcode card indices because Hermes-KMS, EVDI, and NVIDIA numbering changes across boots.

## Punktfunk Probe Result (2026-12-25)

- `az-cloud-ws-probe-hermes-east1c` also has upstream `punktfunk-host`/`punktfunk-web` 0.49.0 and `punktfunk-gamescope` `3.17.0.pfhdr45-1`. `PUNKTFUNK_GAMESTREAM=1` is set in `~/.config/punktfunk/host.env`. Keep Hermes disabled while Punktfunk owns the GameStream ports.
- A stale Moonlight host UUID caused `Found unexpected PC` before pairing. Use an isolated portable Moonlight profile when the host identity changes; Moonlight generates the PIN and `punktfunk-host ctl pin` completes it locally. Require a successful `moonlight list` before streaming.
- Dedicated patched gamescope running `vkcube (test)` passed at 3840×2160@60 with HEVC Main10, zero-copy P010 BT.2020/PQ capture, 60.006 host FPS, and no host drops/repeats in the 30-second recording. The 4-minute-50-second client summary showed 60.00 decode FPS, 59.96 render FPS, 0.00% network drops, and 73 ms average network latency.
- Punktfunk's KWin `Desktop` route negotiated 8-bit SDR; only the dedicated gamescope game route passed HDR. Full HDR desktop acceptance remains open. Capture was planar P010, not packed AR30/AB30/XR30.

## Hermes SDR Fallback Result (2026-12-25)

- Hermes was tested at **2560×2160@60 with HDR explicitly disabled**. Pairing and NVENC worked, but capture remained **AR24 CPU-copy**. The 2-minute-13-second Moonlight summary measured **13.56 incoming/decode/render FPS**, 22.4 ms average host processing, 0.00% network/jitter loss, and 73 ms average network latency.
- This rejects the Hermes/L4 path even for SDR production. The owner requires GPU rendering/capture and considers 13–18 FPS unusable. Do not repeat lower-resolution variants unless those requirements change or a genuinely different GPU capture path is available.

## AMD V710 / Hermes Probe Result (2026-12-25)

- `az-cloud-ws-probe-amd-v710` (`Standard_NV12ads_V710_v5`, eastus) paired and streamed 2560×2160@60 SDR after removing the cloud-image `amdgpu` blacklist entry, installing firmware, setting `hermes_kms_plasma_gpu_pairing = enabled`, forcing the Desktop virtual display, and overriding the seatd unit's `/usr/bin/seatd` condition to the installed `/usr/sbin/seatd` path.
- Host logs confirmed `HERMES-1` with zero-copy DMA-BUF capture and `hevc_vaapi` on the V710. The client used AMD hardware decode with 8-bit HEVC Main/NV12 SDR; no CPU-copy capture fallback was reported.
- The 2-minute-28-second client summary measured **13.56 incoming/decode/render FPS**, 5.9 ms host processing, 0.66 ms decode, 0.00% network/jitter loss, and 68 ms average network latency. The owner observed mostly about 12 FPS with brief 30–48 FPS bursts. This fails the sustained-60-FPS requirement; the exact frame-pacing cause remains unproven.
- The VM is **deallocated**. No persistent `/home` disk was created.
- A follow-up renderer-only probe passed. KWin used only connected `Virtual-1` as primary, and Wayland EGL reported **AMD Radeon PRO V710** with no software-fallback messages after a KWin restart. Required configuration: `initial_enabled=1`, `KWIN_RENDER_NODES=/dev/amd-v710-render`, `KWIN_DRM_DEVICES=/dev/amd-v710-render:/dev/dri/by-path/platform-hermes-kms.0-card`, and a udev rule mapping that alias to the V710 PCI IDs. Hermes was masked during the renderer check, then unmasked and left enabled but inactive.
- The subsequent 2560×2160@60 SDR stream measured **59.71 incoming/decode FPS and 59.70 render FPS** with 0.00% network loss. The HEVC Main10 HDR stream measured **59.69 incoming/decode FPS and 59.60 render FPS**, with 0.00% network loss and 0.14% jitter loss. Live HDR overlay showed **60.36 FPS**. These results pass the production display gate. The VM is deallocated, and `docs/superpowers/specs/2026-12-25-amd-v710-production-design.md` is the approved production specification.
