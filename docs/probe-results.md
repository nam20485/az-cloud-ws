# Production V710 acceptance evidence

## Deployment

- VM: `wsprod-vm`, eastus `Standard_NV12ads_V710_v5`, public IP `40.87.20.237`.
- Spot quota: support ticket `2612250010000626` increased eastus `lowPriorityCores` from 3 to 12. The ticket closed with East US only; backup regions were omitted. V710 family quota is 12.
- OS disk: 1024 GiB `Premium_LRS` P30, 5,000 IOPS / 200 MB/s.
- `/home`: 512 GiB `PremiumV2_LRS`, 22,800 IOPS / 540 MB/s. The disk was a no-op in every reviewed replacement plan.
- Final cloud-init completed with `errors: []` and the bootstrap sentinel present. PowerShell is installed before guest bootstrap. Ubuntu 26.04 uses `libicu78`, `plasma-workspace`, and `plasma-session-wayland`.
- The guest reported AMD Radeon PRO V710 rendering and VAAPI HEVC Main10 decode and encode. All four Hermes-KMS seat brokers were active. Required Hermes listeners were TCP 47984, 47989, 47990, and 48010.
- `Submit-HermesPin.ps1` and `Enable-HermesDirectInternet.ps1` are delivered by cloud-init. Pairing and the `Desktop` app list survived reprovisioning.

## Streaming acceptance

Final continuous-motion run: 2560×2160 at 60 Hz, HEVC Main10 HDR, 60,000 kbps, Moonlight fullscreen.

Host evidence:

- `HERMES-1` zero-copy DMA-BUF capture at 2560×2160.
- `hevc_vaapi` on the AMD Radeon PRO V710 (`/dev/dri/renderD133`).
- Color coding `HDR (Rec. 2020 + SMPTE 2084 PQ)` and color depth `10-bit`.

Client evidence: AMD VAAPI, Main10 bitstream, P010 surfaces.

| Measurement | Result |
|---|---:|
| Duration | 2 min 7 s |
| Incoming frame rate | 60.00 FPS |
| Decode frame rate | 60.00 FPS |
| Render frame rate | 59.89 FPS |
| Host processing latency, min/max/average | 3.9 / 19.6 / 7.7 ms |
| Network frame loss | 0.00% |
| Network jitter loss | 0.07% |
| Average network latency | 65 ms (variance 1 ms) |
| Average decoding time | 0.56 ms |
| Average frame queue delay | 0.03 ms |
| Average rendering time including V-sync | 4.46 ms |

An occluded windowed client was presentation-throttled. Fullscreen was used for acceptance. A static wallpaper can stop advancing `frame_sequence` while vblank continues near 60 Hz, producing a misleading low overlay; GPU-rendered motion restores the actual pipeline rate. The accepted run used continuous motion to distinguish this idle-content effect from GPU or network failure.

## Lifecycle verification

Deallocate/start verification passed. `/home` remained mounted, `/home/nam20485/.config/az-cloud-ws-lifecycle-sentinel` survived, Hermes and all required listeners recovered, and Moonlight returned `Desktop` without re-pairing. Pairing also survived the reviewed VM replacement used for the final configuration.

## Baseline recovery

The VM was deallocated before capture and remains deallocated. Local NVMe is excluded.

- OS snapshot: `/subscriptions/16b01b89-c64e-4261-8a5c-42b5e6786cc8/resourceGroups/rg-wsprod/providers/Microsoft.Compute/snapshots/ws-os-baseline-v1`
- `/home` snapshot: `/subscriptions/16b01b89-c64e-4261-8a5c-42b5e6786cc8/resourceGroups/rg-wsprod/providers/Microsoft.Compute/snapshots/ws-home-baseline-v1`
- Gallery image version: `/subscriptions/16b01b89-c64e-4261-8a5c-42b5e6786cc8/resourceGroups/rg-wsprod/providers/Microsoft.Compute/galleries/wsprod_recovery/images/ubuntu26-v710-v1/versions/1.0.0`

The gallery image is specialized Linux, version `1.0.0` of `ubuntu26-v710-v1` in `wsprod_recovery`, with one eastus `Standard_LRS` replica. The `/home` snapshot is incremental because Premium SSD v2 does not support full snapshots. Its 4096-byte logical-sector format can restore to Premium SSD v2, matching the rollback disk definition. Azure requires its background copy to reach 100% before restoring a disk.

The OS snapshot uses a stable disk resource ID instead of the VM's computed OS-disk attribute. This keeps the snapshot and gallery image unchanged when the VM is replaced. A regression test failed on the original computed reference and passes with the stable reference.

The initial `/home` snapshot apply failed with `OperationNotAllowed: Only incremental snapshots are supported for disks of Sku PremiumV2_LRS`. A contract test reproduced the missing setting, `incremental_enabled = true` passed it, and the corrected apply added exactly one resource with zero changes or deletions.

## Recovery plan verification

`wsprod-recovery-check.tfplan` was generated with the actual gallery image ID and `enable_rollback_disks=true`; it was not applied. JSON inspection confirmed:

- The VM selects the gallery image version through `source_image_id`.
- Only the VM and its `/home` attachment are replaced.
- `azurerm_managed_disk.os_rollback[0]` and `azurerm_managed_disk.home_rollback[0]` are the only additional new resources.
- The active `/home` disk has no delete action.
- Both snapshots and the gallery image version are no-ops.
- `home_disk_preserved=true`, `vm_uses_baseline=true`, `baselines_unchanged=true`, and `rollback_disks_create=true`.

The optional rollback disks remain disabled in the operator configuration and were not created.

## Final Azure inventory

- `wsprod-vm`: `PowerState/deallocated`; both disks remain attached.
- `wsprod-vm-os`: 1024 GiB `Premium_LRS`, 5,000 IOPS / 200 MB/s, `Reserved`.
- `wsprod-home`: 512 GiB `PremiumV2_LRS`, 22,800 IOPS / 540 MB/s, `Reserved`.
- `ws-os-baseline-v1`: `Succeeded`.
- `ws-home-baseline-v1`: incremental, 4096-byte logical sectors, `Succeeded`, `completionPercent = 100.0`.
- Gallery image version `1.0.0`: `Succeeded`.

No optional rollback disk was created. The VM, active disks, snapshots, and gallery image remain in place.

## Final review fixes

The independent reviewer model was unavailable, so a separate self-review was performed against the full working-tree package. It found and fixed four issues in one test-driven pass:

- `Reset-CloudWorkstation` now plans with `-replace=azurerm_linux_virtual_machine.ws`, so reprovision rebuilds the VM instead of no-oping after the baseline is pinned.
- `allowed_source_cidrs` now requires a non-empty list of IPv4 `/32` addresses and rejects `0.0.0.0/0` and `0.0.0.0/32`.
- `Get-CloudWorkstationStatus.ps1` now fails on `llvmpipe`/`softpipe`/`swrast` software rendering, a non-AMD renderer, a non-`radeonsi` VAAPI driver, or missing HEVC Main10 support.
- Baseline capture is gated by `enable_baseline_capture` (default `false`) so a fresh deployment does not capture before validation. Terraform `moved` blocks preserve the already-created production baselines when the flag is enabled.

Each fix had a failing contract test before implementation. The final gate passes **46/46 tests** with **96.67% coverage of 90 PowerShell commands**, and Terraform formatting/validation are green. The refreshed recovery plan still shows VM/attachment replacement plus create-only rollback disks, with active `/home`, both snapshots, and the gallery image unchanged.

`azurerm` 4.81.0 has no `delete_on_termination` argument on `azurerm_virtual_machine_data_disk_attachment`. The implemented protection is the independent persistent `/home` disk, `prevent_destroy = true`, and the saved-plan no-delete guard; live VM replacement and deallocate/start verification preserved the disk and its data.
