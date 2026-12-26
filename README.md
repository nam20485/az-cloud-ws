# az-cloud-ws — Azure Spot GPU Cloud Workstation

A single-user Azure Spot development workstation running **Ubuntu 26.04 + KDE Plasma Wayland** on an **AMD Radeon PRO V710**. Hermes-KMS and Moonlight stream the full desktop at **2560×2160@60 with HEVC Main10 HDR**. Terraform, cloud-init, and cross-platform PowerShell provide reproducible provisioning and lifecycle operations.

## Production status

**Deployed and accepted on 2026-12-25. `wsprod-vm` is deallocated; both persistent disks and all recovery resources are retained.**

- VM: eastus `Standard_NV12ads_V710_v5`, Spot with `Deallocate` eviction policy, public IP `40.87.20.237`.
- OS disk: 1 TiB Premium SSD P30 (`Premium_LRS`), 5,000 IOPS / 200 MB/s.
- `/home`: 512 GiB Premium SSD v2 (`PremiumV2_LRS`), 22,800 IOPS / 540 MB/s.
- Local NVMe: disposable `/mnt/scratch` only; it is excluded from recovery images.
- Final cloud-init completed with `errors: []`. AMD KWin composition, zero-copy Hermes-KMS capture, and VAAPI HEVC encoding were verified.
- `/home` contents, Moonlight pairing, and the `Desktop` app survived reprovisioning and a deallocate/start cycle.
- Validation: **46/46 Pester tests passed**, with **96.67% coverage of 90 PowerShell commands**, plus Terraform formatting and validation.

Detailed evidence is in [`docs/probe-results.md`](docs/probe-results.md).

## Streaming acceptance

The final continuous-motion Moonlight fullscreen run used 2560×2160 at 60 Hz, HEVC Main10 HDR, and a 60,000 kbps stream.

| Measurement | Result |
|---|---:|
| Duration | 2 min 7 s |
| Incoming / decode frame rate | 60.00 / 60.00 FPS |
| Render frame rate | 59.89 FPS |
| Network / jitter loss | 0.00% / 0.07% |
| Host processing average | 7.7 ms |
| Network latency average | 65 ms |
| Decode / render average | 0.56 / 4.46 ms |

The host captured `HERMES-1` through zero-copy DMA-BUF and encoded with `hevc_vaapi` on the V710 using Rec.2020 + SMPTE ST 2084 PQ at 10-bit depth. The local client decoded Main10/P010 with AMD VAAPI.

Fullscreen was required for acceptance because an occluded windowed client was presentation-throttled. A static desktop can also stop producing new frames while vblank continues near 60 Hz; the accepted measurement used continuous GPU-rendered motion.

## Operator commands

Run from the repository root:

| Action | Command | Behavior |
|---|---|---|
| Start the existing VM | `pwsh ./scripts/ws.ps1 up` | Starts the deallocated VM. |
| Stop compute | `pwsh ./scripts/ws.ps1 down` | Deallocates the VM; disks, snapshots, gallery image, and static IP remain. |
| Read state | `pwsh ./scripts/ws.ps1 status` | Reports VM power state, public IP, and `/home` disk ID. |
| Reprovision | `pwsh ./scripts/ws.ps1 reprovision` | Creates a saved Terraform plan that forces VM replacement, refuses any `/home` deletion, then applies the plan. |
| Open SSH | `pwsh ./scripts/ws.ps1 connect` | Opens an SSH session to the workstation. |
| Open Web UI tunnel | `pwsh ./scripts/ws.ps1 connect -Tunnel` | Forwards `127.0.0.1:47990` over SSH; the UI is not exposed publicly. |
| Refresh source IP access | `pwsh ./scripts/ws.ps1 update-access` | Restricts SSH and Moonlight ingress to the operator's current public IPv4 `/32`. This is a runtime override; the next `reprovision` re-applies the `local.auto.tfvars` CIDR, so re-run it after reprovisioning if your IP changed. |
| Run guest health checks | `pwsh ./scripts/ws.ps1 probe` | Runs the delivered PowerShell status script over SSH. |

Cloud-init also delivers `Submit-HermesPin.ps1` and `Enable-HermesDirectInternet.ps1` for scriptable pairing. Pairing state remains on the persistent `/home` disk.

## Baseline and recovery

The deallocated baseline consists of these Azure resources:

- OS snapshot: `/subscriptions/16b01b89-c64e-4261-8a5c-42b5e6786cc8/resourceGroups/rg-wsprod/providers/Microsoft.Compute/snapshots/ws-os-baseline-v1`
- `/home` snapshot: `/subscriptions/16b01b89-c64e-4261-8a5c-42b5e6786cc8/resourceGroups/rg-wsprod/providers/Microsoft.Compute/snapshots/ws-home-baseline-v1`
- Compute Gallery image version: `/subscriptions/16b01b89-c64e-4261-8a5c-42b5e6786cc8/resourceGroups/rg-wsprod/providers/Microsoft.Compute/galleries/wsprod_recovery/images/ubuntu26-v710-v1/versions/1.0.0`

The gallery image is specialized Linux, published in eastus with `Standard_LRS` storage. The `/home` snapshot is incremental, as required by Premium SSD v2, and its 4096-byte sector format restores to the Premium SSD v2 rollback disk. Normal reprovisioning selects the gallery image through `baseline_image_version_id` and reattaches the existing `/home` disk while leaving both snapshots and the gallery image unchanged. The operator-local `infra/terraform/local.auto.tfvars` carries that image ID; it is gitignored.

Baseline capture is controlled by `enable_baseline_capture`, which defaults to `false` and is enabled only after a validated deployment. The operator-local configuration enables it for this captured production state. Optional rollback resources are controlled by `enable_rollback_disks`, which also defaults to `false`. When explicitly enabled, Terraform creates **new** OS and `/home` disks from the snapshots as staging copies; it does not overwrite either active disk or attach them automatically. Attaching rollback disks is a separate owner-approved operation. Local NVMe is never captured or restored.

Terraform exports `os_snapshot_id`, `home_snapshot_id`, and `baseline_image_version_id` for automation. Scheduled snapshots and Azure Backup remain optional follow-up work.

## Repository layout

```text
az-cloud-ws/
├── infra/terraform/                 # Azure resources, cloud-init template, recovery resources
├── scripts/
│   ├── ws.ps1                       # Operator CLI
│   ├── validation.ps1               # Pester + Terraform validation gate
│   └── bootstrap/                   # Guest bootstrap, health, and pairing helpers
├── src/AzCloudWs/                   # PowerShell lifecycle module
├── tests/                           # Pester 5 tests
├── docs/probe-results.md            # Production acceptance and recovery evidence
└── docs/superpowers/                # Approved production specification and execution plan
```

## Validation and documents

Run the complete offline gate with:

```bash
pwsh -NoProfile -File scripts/validation.ps1
git diff --check
```

| Document | Contents |
|---|---|
| [`NEXT-SESSION-PROMPT.md`](NEXT-SESSION-PROMPT.md) | Current production handoff and operating boundaries |
| [`docs/01-design.md`](docs/01-design.md) | Design decisions and rationale |
| [`docs/02-architecture-guide.md`](docs/02-architecture-guide.md) | Resource, boot, display, and recovery architecture |
| [`docs/03-development-plan.md`](docs/03-development-plan.md) | Implementation phases and acceptance criteria |
| [`docs/04-setup-guide.md`](docs/04-setup-guide.md) | Client setup and operator procedures |
| [`docs/superpowers/specs/2026-12-25-amd-v710-production-design.md`](docs/superpowers/specs/2026-12-25-amd-v710-production-design.md) | Approved AMD V710 production specification |
