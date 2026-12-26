# Handoff Prompt for New Session

Open `~/src/github/nam20485/az-cloud-ws/` in VS Code and point the agent at this file. The production implementation is on branch `amd-v710-production` in `/tmp/az-cloud-ws-amd-v710`; changes are committed on the branch and pushed to origin (PR #1).

---

## Current state (2026-12-25)

Production is deployed and accepted. **`wsprod-vm` is deallocated in `rg-wsprod`; keep it deallocated until the owner explicitly asks to start it.** Its static public IP is `40.87.20.237`.

- eastus Azure Spot `Standard_NV12ads_V710_v5`, Ubuntu 26.04, KDE Plasma Wayland, SDDM autologin.
- Hermes 0.8.1 + Hermes-KMS 0.5.0, native Moonlight 6.2.0 on the Debian 13 client.
- Persistent 1 TiB Premium SSD P30 OS disk at 5,000 IOPS / 200 MB/s.
- Persistent 512 GiB Premium SSD v2 `/home` at 22,800 IOPS / 540 MB/s.
- Local NVMe is disposable `/mnt/scratch`; it holds no credentials, pairing state, or other durable data.
- Final cloud-init completed with `errors: []`.
- `/home` data, Moonlight pairing, and the `Desktop` app survived reprovisioning and deallocate/start verification.

Support ticket `2612250010000626` is closed. It raised eastus regional Spot `lowPriorityCores` and the V710 family limit to 12 vCPUs. No backup-region quota was granted.

## Measured production acceptance

The final 2-minute-7-second continuous-motion fullscreen stream at 2560×2160@60 used HEVC Main10 HDR:

- 60.00 incoming FPS, 60.00 decode FPS, 59.89 render FPS.
- 0.00% network loss and 0.07% jitter loss.
- 7.7 ms average host processing, 65 ms network latency, 0.56 ms decode, and 4.46 ms rendering.
- Host: `HERMES-1` zero-copy DMA-BUF, V710 `hevc_vaapi`, Rec.2020 + SMPTE ST 2084 PQ, 10-bit.
- Client: AMD VAAPI, Main10 bitstream, P010 surfaces.

Fullscreen was necessary because an occluded windowed client was presentation-throttled. Static wallpaper can stop new frames while vblank continues near 60 Hz; use continuous GPU-rendered motion for performance checks. Full evidence is in `docs/probe-results.md`.

## Read first

1. `AGENTS.md` for hard rules.
2. `README.md` for current commands and resource state.
3. `docs/superpowers/specs/2026-12-25-amd-v710-production-design.md` for the approved production contract.
4. `docs/01-design.md`, `docs/02-architecture-guide.md`, `docs/03-development-plan.md`, and `docs/04-setup-guide.md` for broader design and operator context.
5. `docs/probe-results.md` for measured deployment, streaming, lifecycle, and recovery evidence.

## Daily operation

```bash
pwsh ./scripts/ws.ps1 up                 # owner-authorized start
pwsh ./scripts/ws.ps1 status
pwsh ./scripts/ws.ps1 probe
pwsh ./scripts/ws.ps1 connect
pwsh ./scripts/ws.ps1 connect -Tunnel    # https://127.0.0.1:47990
pwsh ./scripts/ws.ps1 down               # owner-authorized deallocate
```

`update-access` refreshes SSH/Moonlight ingress to the operator's current public IPv4 `/32`. `reprovision` writes and inspects a saved Terraform plan that forces VM replacement and refuses a plan containing `/home` deletion. Cloud resource creation, modification, deletion, startup/shutdown, and Spot eviction all require explicit owner authorization.

## Baseline recovery resources

- OS snapshot: `/subscriptions/16b01b89-c64e-4261-8a5c-42b5e6786cc8/resourceGroups/rg-wsprod/providers/Microsoft.Compute/snapshots/ws-os-baseline-v1`
- `/home` snapshot: `/subscriptions/16b01b89-c64e-4261-8a5c-42b5e6786cc8/resourceGroups/rg-wsprod/providers/Microsoft.Compute/snapshots/ws-home-baseline-v1`
- Gallery image version: `/subscriptions/16b01b89-c64e-4261-8a5c-42b5e6786cc8/resourceGroups/rg-wsprod/providers/Microsoft.Compute/galleries/wsprod_recovery/images/ubuntu26-v710-v1/versions/1.0.0`

The specialized Linux image is `ubuntu26-v710-v1` version `1.0.0` in gallery `wsprod_recovery`, replicated once in eastus with `Standard_LRS`. The `/home` snapshot is incremental because Premium SSD v2 requires it; its 4096-byte sector format restores to Premium SSD v2. Terraform exports all three IDs. The gitignored `infra/terraform/local.auto.tfvars` pins `baseline_image_version_id` so normal reprovisioning uses the captured OS image, reattaches the existing `/home` disk, and leaves the baseline resources unchanged.

`enable_baseline_capture` defaults to `false`; enable it only after a validated deployment. It is `true` in the operator-local configuration for this captured production state. `enable_rollback_disks` also defaults to `false`. Enabling it creates new OS and `/home` staging disks from the baseline snapshots; it never overwrites active data or attaches them automatically. Do not create or attach those disks without owner approval. Local NVMe is excluded from snapshots, images, and rollback.

## Safety boundaries

- Never run un-scoped `terraform destroy`. Preserve `azurerm_managed_disk.home` and its `prevent_destroy` guard.
- Never format or overwrite the persistent `/home` disk during normal operations or reprovisioning.
- Do not commit or push unless the owner explicitly asks.
- Keep port 47990 off the public NSG. Use the SSH tunnel for the Hermes Web UI.
- No Flatpak or Snap packages. Scripts and guest bootstrap logic use cross-platform PowerShell.
- Do not place credentials, private keys, or admin passwords in source, cloud-init, Terraform state, documentation, or logs.
- Do not touch the local machine's Sunshine installation or display configuration.
- Do not repeat rejected L4/CPU-copy, Punktfunk game-only, or Windows Parsec probes as substitutes for the accepted production path.

## Validation and remaining work

The offline gate is:

```bash
pwsh -NoProfile -File scripts/validation.ps1
git diff --check
```

Latest result: **46/46 tests passed**, **96.67% coverage of 90 PowerShell commands**, with Terraform formatting and validation green. Remove the generated `coverage.xml` after validation if it is not needed for inspection.

No production implementation phase remains open. Optional follow-up work includes scheduled snapshots or Azure Backup, each requiring a new owner-approved change. Keep the production VM, both active disks, both snapshots, and the gallery image unless the owner explicitly authorizes a different lifecycle action.
