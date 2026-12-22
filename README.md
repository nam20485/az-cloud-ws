# az-cloud-ws — Azure Spot GPU Cloud Workstation

A single-user, Spot-priced cloud development workstation on **Azure** running **Ubuntu 24.04 LTS + KDE Plasma 6 (Wayland)** with **NVIDIA A10 (GRID)**, remote desktop streaming via **Sunshine + Moonlight (HEVC Main10, HDR10 target)**, a persistent `/home` managed disk, fast local temp storage for scratch/build caches, and reproducible **Terraform + PowerShell (`pwsh`) + cloud-init** provisioning.

## Status

- **Design options decided** (2026-12-22): Azure Spot `NVadsA10_v5` family (chosen over AMD `NV12ads_V710_v5` specifically for stronger NVENC + KDE Wayland HDR10 support), region `westus3` primary, Sunshine + Moonlight, persistent `/home` disk.
- **Docs written for owner review** — implementation (Terraform module, `ws.ps1` CLI, cloud-init scripts, Pester tests) has **not** been written yet. No cloud resources have been created.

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
- **Moonlight client**: Moonlight Qt **6.2.0** (Flathub `com.moonlight_stream.Moonlight`) on local Debian 13 Plasma Wayland with AMD RX 6700 XT.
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
