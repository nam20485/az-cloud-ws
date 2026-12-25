# az-cloud-ws — Azure Spot GPU Cloud Workstation

A single-user, Spot-priced cloud development workstation on **Azure** running **Ubuntu 26.04 + KDE Plasma Wayland** with **AMD Radeon PRO V710**, remote desktop streaming via **Hermes + Moonlight (HEVC Main10 HDR)**, persistent Premium SSD v2 OS and `/home` disks, fast local NVMe scratch, and reproducible **Terraform + PowerShell (`pwsh`) + cloud-init** provisioning.

## Status

- **Design options decided** (2026-12-25): eastus `Standard_NV12ads_V710_v5`, persistent 128 GiB Premium SSD v2 OS and 512 GiB Premium SSD v2 `/home`, both at 22,800 IOPS / 540 MB/s. Local NVMe is disposable `/mnt/scratch` only. The earlier A10/westus3 direction is superseded.
- **Design docs approved by owner (2026-12-22)** — Track 1 (local client prep) in progress. Azure CLI **2.94.1** and `vainfo` **2.22.0** are installed user-locally; RX 6700 XT HEVC Main/Main10 hardware decode is verified. Moonlight **6.2.0** is built and installed at `~/.local/bin/moonlight`; its PowerShell launcher selects native Wayland, AMD decode, and user-local Mesa **26.1.6**, and its Vulkan HDR10 capability check passes. Implementation of Terraform module, `ws.ps1` CLI, cloud-init scripts, and Pester tests has **not** been written yet. No production workstation has been deployed.
- **Windows L4/Parsec probe completed (2026-12-24):** the disposable GCP VM `az-cloud-ws-probe-vws` is **stopped** with its disk preserved. The OMEN EDID override enabled 3840×2160, and Parsec negotiated 10-bit HEVC with AMD software decoding. Windows reported `advancedColorSupported = false`, and Parsec explicitly does not support HDR, so this path is excluded for the HDR requirement.

## Current Probe Results (2026-12-25)

The GCP L4/Hermes probe reached a **partial** 4K HDR result. Moonlight paired, Hermes-KMS created `Virtual-1` at 3840×2160@60 with HDR/WCG, and a usable KDE desktop streamed with HEVC 10-bit HDR, Rec.2020 + SMPTE ST 2084 PQ, about 43 ms network latency, 0% drops, and no DMA-BUF/OpenGL import errors. The initial 4K60 HEVC Main10 SDR path also worked.

Full acceptance is blocked by the capture path: Hermes still reports 8-bit **AR24 CPU copy**, with a measured slow path of about **13.5 FPS** and **40 ms host processing per frame**. The official `hermes-kms-compositor` 0.5.0-1 package is installed and its preload is mapped, but the 10-bit GPU-captured path has not activated. Production implementation remains gated on a sustained 60 FPS AR30/AB30/XR30 result.

The 2026-12-25 Punktfunk 0.49.0 / patched-gamescope probe passed a **dedicated game** stream at 3840×2160@60 with HEVC Main10 and zero-copy P010 BT.2020/PQ. The host recording measured 60.006 FPS with zero drops/repeats; Moonlight reported 60.00 decode FPS and 59.96 render FPS over 4 minutes 50 seconds. Punktfunk's KWin `Desktop` route negotiated 8-bit SDR, so a usable full HDR desktop remains unproven. The successful capture was P010 rather than packed AR30/AB30/XR30.

A separate Hermes test at **2560×2160@60 SDR** also failed production acceptance: AR24 CPU-copy capture with **13.56 incoming/decode/render FPS** over 2 minutes 13 seconds, despite 0.00% network/jitter loss. GPU rendering/capture is a hard requirement, and 13–18 FPS is unusable, so lower-resolution SDR does not rescue the Hermes/L4 path.

The Azure AMD V710 probe reached zero-copy DMA-BUF capture and VAAPI HEVC at **2560×2160@60 SDR**, but still failed acceptance: **13.56 incoming/decode/render FPS** over 2 minutes 28 seconds, with 5.9 ms host processing, 0.66 ms decode, 0.00% network/jitter loss, and 68 ms average network latency. The encoded stream was 8-bit HEVC Main/NV12. The exact host frame-pacing cause is unproven. `az-cloud-ws-probe-amd-v710` is **deallocated** and had no persistent `/home` disk.

A follow-up renderer-only test passed: KWin used only connected `Virtual-1` as primary, and Wayland EGL reported **AMD Radeon PRO V710** with no software-fallback messages after a KWin restart. The working configuration uses `initial_enabled=1`, a udev `/dev/amd-v710-render` alias, `KWIN_RENDER_NODES=/dev/amd-v710-render`, and `KWIN_DRM_DEVICES=/dev/amd-v710-render:/dev/dri/by-path/platform-hermes-kms.0-card`. Hermes was masked during the check and later unmasked but left inactive.

The subsequent SDR stream measured **59.71 incoming/decode FPS and 59.70 render FPS** with 0.00% network loss. The HEVC Main10 HDR stream measured **59.69 incoming/decode FPS and 59.60 render FPS**, with 0.00% network loss and 0.14% jitter loss. Live HDR overlay showed **60.36 FPS**. The production display gate passed; the approved specification is `docs/superpowers/specs/2026-12-25-amd-v710-production-design.md`.

All three VMs are stopped. `az-cloud-ws-probe-hermes-east1c` was created from the original Hermes disk after `advice.capacity` recommended that zone; `us-west1-b` VM creation failed with a stockout. The original disks, the `us-west1-b` and `us-east1-c` disks, and snapshot `az-cloud-ws-probe-hermes-west1b-seed` remain at approximately **$54.40/month**, plus snapshot storage. Cleanup requires owner approval. No production Terraform, PowerShell module, cloud-init scripts, or Pester tests have been written yet.

## Documents

| Document | Contents |
|---|---|
| [`NEXT-SESSION-PROMPT.md`](NEXT-SESSION-PROMPT.md) | Copy-paste handoff prompt for opening a fresh agent session in VS Code at this folder |
| [`docs/01-design.md`](docs/01-design.md) | Approved direction, decisions and rationale, architecture specification, storage/network/security model, HDR/10-bit pipeline, failure modes |
| [`docs/02-architecture-guide.md`](docs/02-architecture-guide.md) | Component topology, resource map, boot/re-provision state machines, process and session architecture, EDID/display pipeline, cost model |
| [`docs/03-development-plan.md`](docs/03-development-plan.md) | Phased implementation plan (Phase 0 HDR/quota probe through Phase 5 hardening), file layout, test strategy and acceptance criteria |
| [`docs/04-setup-guide.md`](docs/04-setup-guide.md) | Operator guide for local Debian 13 client setup, EDID capture, Azure CLI/quota setup, manual Phase-0 probe, deployment and day-2 operations |

## Pinned Inputs (verified 2026-12-22)

- **VM size (default)**: `Standard_NV12ads_A10_v5` — 12 vCPU, 110 GiB RAM, 1/3 NVIDIA A10 (8 GB VRAM), 360 GiB local temp disk. Spot price **$0.167798/h** in `westus3` (on-demand $0.908/h).
- **Persistent `/home` disk**: Premium SSD (P15, 256 GiB) = **$34.56/month** in `westus3`. Billed even while the VM is stopped/deallocated.
- **OS**: Canonical Ubuntu `24.04` LTS (`Canonical:ubuntu-24_04-lts:server`), Gen 2, Secure Boot and vTPM disabled.
- **NVIDIA GRID driver**: `595.91.07` (vGPU **20.2**), Microsoft Azure GRID installer, SHA-256 verified.
- **Sunshine host**: `2026.914.233613` Ubuntu 24.04 `.deb` (KMS-capable package, not AppImage/Flatpak), SHA-256 verified.
- **Moonlight client**: Moonlight Qt **6.2.0** (native source build at pinned commit against Debian 13 system Qt 6 Wayland — no Flatpak or Snap; official AppImage bundles XCB-only Qt) on local Debian 13 Plasma Wayland with AMD RX 6700 XT.
- **Toolchain pins**: Terraform `hashicorp/azurerm` provider `4.81.0` (exact pin + lock file), guest PowerShell (`pwsh`) `7.7.1` Linux x64 tarball (SHA-256 pinned).

## Planned Repository Layout (after spec approval)

```
az-cloud-ws/
├── README.md
├── AGENTS.md
├── .gitignore
├── config/
│   └── edid/
│       ├── README.md
│       └── omen-32-oled-dp-edid.bin   # Captured from local OMEN 32 OLED over DP (384 B)
├── docs/
│   ├── 01-design.md
│   ├── 02-architecture-guide.md
│   ├── 03-development-plan.md
│   └── 04-setup-guide.md
├── infra/
│   └── terraform/                      # Phase 1 (planned, not yet written)
├── src/
│   └── AzCloudWs/                      # Phase 2 PowerShell module (planned)
├── scripts/
│   ├── ws.ps1                          # Friendly CLI entry point (planned)
│   ├── bootstrap/                      # cloud-init invoked pwsh scripts (planned)
│   └── validation.ps1                  # Pester + Terraform gate (planned)
└── tests/                              # Pester 5 tests (planned)
```
