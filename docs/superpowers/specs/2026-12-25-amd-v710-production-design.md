# Production Design — AMD V710 HDR Cloud Workstation

**Date:** 2026-12-25
**Status:** Approved by owner
**Supersedes:** the earlier NVIDIA A10 / westus3 / Sunshine production direction

## 1. Outcome

Deploy one on-demand Azure Spot development workstation with a persistent operating-system disk, a separate persistent `/home` disk, and high-speed disposable NVMe scratch storage. The full KDE desktop must stream at **2560×2160@60 with HEVC Main10 HDR, GPU composition, zero-copy capture, and hardware decoding** on the operator's client.

Production behavior must match the validated AMD V710 probe, not an untested GPU or OS substitution.

## 2. Validated evidence

- AMD KWin composition on the Radeon PRO V710 passed with only `Virtual-1` connected and no software-rendering fallback.
- The 2560×2160@60 SDR stream measured **59.71 incoming/decode FPS** and **59.70 render FPS**, with 0.00% network loss.
- The 2560×2160@60 HDR stream measured **59.69 incoming/decode FPS** and **59.60 render FPS**, with 0.00% network loss and 0.14% jitter loss.
- A live HDR overlay reported **60.36 FPS**, HEVC 10-bit HDR, 0.00% drops, and 0.56 ms local decode time.
- Hermes confirmed zero-copy DMA-BUF capture and VAAPI HEVC with Rec.2020 + SMPTE ST 2084 PQ. The client decoded HEVC Main10/P010 with VAAPI.

## 3. Approved decisions

| Area | Decision |
|---|---|
| Provider | Azure Spot standalone Linux VM |
| Region / SKU | eastus / `Standard_NV12ads_V710_v5` |
| Guest OS | Ubuntu 26.04 with KDE Plasma Wayland and SDDM autologin |
| Streaming | Hermes 0.8.1 + Hermes-KMS 0.5.0 + native Moonlight 6.2.0 |
| OS disk | **1 TiB persistent Premium SSD P30**, 5,000 IOPS and 200 MB/s; estimated **$135.17/month**. Premium SSD v2 is rejected for the boot disk because the VM schema does not accept it |
| `/home` disk | **512 GiB persistent Premium SSD v2**, 22,800 IOPS and 540 MB/s; estimated **$158.95/month** |
| Scratch | Included local NVMe mounted at `/mnt/scratch`, for disposable build/cache data only |
| OS lifetime | Persistent managed OS disk. Ephemeral OS is rejected because stop-deallocate is unsupported |
| `/home` lifetime | Persistent managed disk with `prevent_destroy = true` and a saved-plan no-delete guard; `azurerm` 4.81.0 has no `delete_on_termination` attachment argument |
| VM lifecycle | Spot `Deallocate`, `max_bid_price = -1`; routine teardown never destroys either managed disk |
| Provisioning | Pinned Terraform + `azurerm` 4.81.0, thin cloud-init, and cross-platform PowerShell 7.7.1 |
| Tests | Pester 5 with more than 85% PowerShell command coverage, plus Terraform and live acceptance checks |

The two managed disks total **$294.12/month** at current eastus LRS pricing using 730 hours/month. Local NVMe has no additional charge. VM compute, snapshots, and network egress are separate.

## 4. Resource architecture

Terraform creates and names a resource group, VNet/subnet, NSG, static public IP, NIC, Spot VM, and the two persistent managed disks. The VM and disks must remain in eastus. A static public IP survives normal deallocate/start cycles.

The operating system is reproducible from cloud-init and PowerShell. `/home` is never formatted during normal operations or reprovisioning. Local NVMe is initialized only after checking for an existing filesystem and is mounted at `/mnt/scratch`; no credentials, repositories, pairing state, or other durable user data may be stored there.

## 5. Guest display configuration

The bootstrap reproduces the working probe configuration:

- Install `linux-firmware` and remove only the cloud image's `blacklist amdgpu` entry.
- Install the pinned Hermes, Hermes-KMS DKMS, compositor, and seatd packages after SHA-256 verification.
- Configure Hermes-KMS with `initial_enabled=1` so KWin can select the Hermes host output.
- Create a stable `/dev/amd-v710-render` udev alias from PCI IDs `1002:7461`.
- Set `KWIN_RENDER_NODES=/dev/amd-v710-render` and `KWIN_DRM_DEVICES=/dev/amd-v710-render:/dev/dri/by-path/platform-hermes-kms.0-card` for KWin.
- Set `hermes_kms_plasma_gpu_pairing = enabled`, `capture = kms`, `encoder = vaapi`, `hevc_mode = 3`, and `av1_mode = 1`.
- Override the seatd unit's executable condition to the installed `/usr/sbin/seatd` path.
- Configure `Desktop` with `virtual-display = true`, `force-virtual-display = true`, and `virtual-display-layout = exclusive`.
- Keep exactly one Hermes user service active with the expected listeners.

Any `No render node`, `EGL setup failed`, `falling back to sw`, or Wayland `llvmpipe` result is a hard acceptance failure.

## 6. Access and secrets

SSH and Moonlight ports are allowed only from the operator's current public IP or explicit `/32` CIDRs. The Hermes Web UI remains reachable through `https://127.0.0.1:47990` over an SSH local forward. No public UI rule is created.

No passwords, private keys, API keys, or admin credentials may appear in cloud-init, Terraform state, source files, documentation, or logs. Admin credentials are created interactively by the operator. Pairing state belongs under the persistent `/home`, never on scratch or ephemeral storage.

## 7. Operator lifecycle

The `AzCloudWs` PowerShell module exposes `Start-CloudWorkstation`, `Stop-CloudWorkstation`, `Get-CloudWorkstation`, `Reset-CloudWorkstation`, and `Connect-CloudWorkstation`, with access-update and probe helpers implemented by the same module.

Routine `down` uses Azure deallocation and preserves both managed disks. `up` starts the existing VM. Reprovision requires a saved plan and a hard stop if any action against the home disk includes deletion. Un-scoped `terraform destroy` is not an operator workflow.

Provisioning, reprovisioning, and pairing are scriptable without interactive steps. Saved plans and the baseline image recreate the VM while `/home` preserves user and pairing state. Automated helpers may generate ephemeral Hermes admin credentials in memory for API pairing; no credentials are persisted in source, state, or logs, and no manual Web UI visit is required.

## 8. Validation and acceptance

Before cloud deployment:

1. Run `terraform fmt -check` and `terraform validate` without creating resources.
2. Run Pester 5 tests with mocks for Azure and SSH, exceeding 85% command coverage.
3. Run script and document consistency checks, including `git diff --check`.

After owner-authorized deployment:

1. Verify persistent OS and `/home` attachment, capacity, Premium SSD v2 performance settings, and scratch mount.
2. Verify AMD initialization, KWin renderer, Hermes-KMS cards, seat brokers, and VAAPI capabilities.
3. Pair one client and measure 2560×2160@60 HEVC Main10 HDR with zero-copy capture and a usable desktop.
4. Require approximately 60 FPS with no sustained software-rendering or CPU-copy capture path.
5. Stop and start the VM, then verify `/home` contents and pairing state survive.
6. Deallocate after acceptance. Disk retention and future deletion are separate owner-gated decisions.

## 9. Baseline image and recovery

After the first validated deployment, deallocate the VM and capture managed-disk snapshots of both persistent disks. Publish the OS snapshot as Azure Compute Gallery image version `ubuntu26-v710-v1`. Record the image and snapshot resource IDs in deployment outputs.

Normal reprovisioning creates the VM from that image and attaches the existing persistent `/home` disk. OS rollback creates a fresh OS disk from the baseline snapshot. Full rollback restores `/home` to a new disk rather than overwriting the active disk. Local NVMe is excluded from all recovery operations.

Scheduled snapshots or Azure Backup are optional follow-up work and remain owner-gated.
