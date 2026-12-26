# AMD V710 Production Workstation Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build, validate, deploy, and capture a recoverable eastus AMD V710 workstation with 2560×2160@60 HEVC Main10 HDR and persistent OS and `/home` disks.

**Architecture:** Terraform owns Azure resources while cloud-init invokes a pinned PowerShell bootstrap that reproduces the validated Hermes/KWin configuration. A mock-tested `AzCloudWs` module supplies lifecycle operations. Deployment follows offline validation; baseline disk snapshots and a Compute Gallery image provide recovery.

**Tech Stack:** Terraform `azurerm` 4.81.0, PowerShell 7.7.1, Pester 5, Ubuntu 26.04, Hermes 0.8.1, Hermes-KMS 0.5.0, AMD VAAPI, Moonlight 6.2.0.

**Spec:** `docs/superpowers/specs/2026-12-25-amd-v710-production-design.md`

## Global Constraints

- Production SKU and region are exactly `Standard_NV12ads_V710_v5` in eastus.
- OS is a persistent 1 TiB Premium SSD P30 at 5,000 IOPS and 200 MB/s; `/home` is a persistent 512 GiB Premium SSD v2 at 22,800 IOPS and 540 MB/s. Premium SSD v2 is not valid for the VM boot disk.
- `/home` has `prevent_destroy = true` and a saved-plan no-delete guard; `azurerm` 4.81.0 has no `delete_on_termination` attachment argument. No un-scoped `terraform destroy` or formatting of `/home`.
- Local NVMe is disposable `/mnt/scratch` only. Ephemeral OS is forbidden.
- Use host-native packages only; no Flatpak or Snap. Pin external installers by URL and SHA-256.
- No secrets in cloud-init, Terraform state, source, documentation, or logs. The Hermes UI is SSH-tunnel-only.
- PowerShell lifecycle functions use approved verbs. Pester 5 mocks Azure and SSH and exceeds 85% command coverage, with one `BeforeAll` per `Describe` and no Markdown fences in double-quoted here-strings.
- Do not commit or push without separate owner approval.

## Review Focus

- Home-disk deletion or formatting must abort even when VM replacement is requested; test in Task 2 and Task 4.
- Missing or changed SSH source CIDRs must never expand access to `0.0.0.0/0`; test in Task 2.
- AMD or KWin software fallback must fail acceptance; test in Task 3 and Task 7.
- Missing SHA-256 or installer-version changes must stop bootstrap; test in Task 3.
- Stop/deallocate must preserve both managed disks and their attachment metadata; test in Task 4 and Task 7.
- Baseline recovery must restore to new disks and never overwrite the active home disk; test in Task 7.

---

### Task 1: Terraform root and variable contract

**Files:**
- Create: `infra/terraform/main.tf`
- Create: `infra/terraform/variables.tf`
- Create: `infra/terraform/outputs.tf`
- Create: `infra/terraform/versions.tf`
- Create: `infra/terraform/terraform.tfvars.example`
- Create: `tests/TerraformContract.Tests.ps1`

**Interfaces:**
- Consumes: spec storage, region, network, and lifecycle decisions.
- Produces: variables `name_prefix`, `location`, `vm_size`, `admin_username`, `ssh_public_key`, `allowed_source_cidrs`, `os_disk_size_gb`, `home_disk_size_gb`, `disk_iops`, `disk_throughput_mbps`, `baseline_image_version_id`, and outputs `vm_name`, `public_ip_address`, `home_disk_id`, `os_disk_id`.

- [ ] **Step 1: Write failing contract tests**

`tests/TerraformContract.Tests.ps1` reads the Terraform files and asserts `azurerm` is pinned to `4.81.0`, defaults are eastus and `Standard_NV12ads_V710_v5`, disk sizes are 1024/512, performance is 22,800/540, `/home` uses Premium SSD v2 with `prevent_destroy`, the OS uses Premium LRS, and no unsupported `delete_on_termination` attachment argument is present.

- [ ] **Step 2: Run tests to verify they fail**

Run: `pwsh -NoProfile -Command "Invoke-Pester -Path tests/TerraformContract.Tests.ps1 -Output Detailed"`
Expected: FAIL because the Terraform root does not exist.

- [ ] **Step 3: Implement the Terraform root and variable contract**

Pin `required_version` and `azurerm`, define all variables and outputs, and supply the example tfvars without secrets or permissive CIDRs.

- [ ] **Step 4: Run tests and Terraform validation**

Run: the Pester command above plus `terraform -chdir=infra/terraform init -backend=false -input=false && terraform -chdir=infra/terraform fmt -check && terraform -chdir=infra/terraform validate`.
Expected: tests pass; Terraform initializes without a backend or resource creation and validates cleanly.

### Task 2: Azure network, disks, VM, and recovery inputs

**Files:**
- Modify: `infra/terraform/main.tf`
- Modify: `infra/terraform/outputs.tf`
- Create: `infra/terraform/compute.tf`
- Create: `infra/terraform/network.tf`
- Create: `infra/terraform/storage.tf`
- Modify: `tests/TerraformContract.Tests.ps1`

**Interfaces:**
- Consumes: Task 1 variables and outputs.
- Produces: VNet/subnet/NSG/NIC/static public IP, Spot VM, Premium SSD v2 OS and home disks, attachment metadata, optional `baseline_image_version_id` used as the VM image when non-empty.

- [ ] **Step 1: Add failing resource tests**

Assert the NSG has no public 47990 rule and no `0.0.0.0/0`, the VM is Spot `Deallocate` with Secure Boot/vTPM disabled, Premium SSD v2 is used for both disks, `/home` is protected, and `baseline_image_version_id` can select an image without recreating `/home`.

- [ ] **Step 2: Run tests to verify they fail**

Run: `Invoke-Pester -Path tests/TerraformContract.Tests.ps1 -Output Detailed`.
Expected: FAIL because resources and image selection are missing.

- [ ] **Step 3: Implement resources**

Create the network and two persistent disks. Set `disk_iops_read_write = 22800` and `disk_throughput_read_write = 540` for Premium SSD v2 performance. Keep the OS disk persistent and never use ephemeral placement. Use `baseline_image_version_id` when supplied, otherwise the Ubuntu 26.04 image used by the validated probe.

- [ ] **Step 4: Re-run contract tests and validation**

Run the same Pester and Terraform commands from Task 1.
Expected: all checks pass with no cloud resources created.

### Task 3: Pinned bootstrap and validated display/storage configuration

**Files:**
- Create: `infra/cloud-init/cloud-config.yaml.tftpl`
- Create: `scripts/bootstrap/Initialize-CloudWorkstation.ps1`
- Create: `scripts/bootstrap/Get-CloudWorkstationStatus.ps1`
- Create: `tests/Bootstrap.Tests.ps1`

**Interfaces:**
- Consumes: Task 2 VM custom data and probe configuration.
- Produces: pinned Hermes/KWin configuration, `/mnt/scratch`, a guest status command returning renderer, VAAPI, and listener facts.

- [ ] **Step 1: Write failing bootstrap tests**

Assert every external installer has a URL and SHA-256, cloud-init only writes and invokes `Initialize-CloudWorkstation.ps1`, AMD blacklist removal is narrow, `/dev/amd-v710-render` uses `1002:7461`, KWin variables match the spec, `initial_enabled=1`, `/usr/sbin/seatd` is used, `Desktop` is exclusive, and no command formats `/home` or uses Flatpak/Snap.

- [ ] **Step 2: Run tests to verify they fail**

Run: `Invoke-Pester -Path tests/Bootstrap.Tests.ps1 -Output Detailed`.
Expected: FAIL because bootstrap files do not exist.

- [ ] **Step 3: Implement cloud-init and bootstrap**

Install `linux-firmware`, KDE, and the four pinned Hermes/KMS packages plus PowerShell 7.7.1. Apply the exact probe configuration and create `/mnt/scratch` only after checking for an existing filesystem. Keep `/home` untouched. `Get-CloudWorkstationStatus.ps1` reports the active renderer, AMD VAAPI profiles, seat brokers, and Hermes listeners for acceptance.

- [ ] **Step 4: Run bootstrap tests**

Run: `Invoke-Pester -Path tests/Bootstrap.Tests.ps1 -Output Detailed`.
Expected: all assertions pass, including no forbidden package or destructive storage operation.

### Task 4: Mock-tested AzCloudWs lifecycle module

**Files:**
- Create: `src/AzCloudWs/AzCloudWs.psd1`
- Create: `src/AzCloudWs/AzCloudWs.psm1`
- Create: `src/AzCloudWs/Private/Invoke-AzCli.ps1`
- Create: `src/AzCloudWs/Private/Invoke-TerraformCli.ps1`
- Create: `tests/CloudWorkstation.Tests.ps1`

**Interfaces:**
- Consumes: Task 2 outputs and Task 3 guest status command.
- Produces: `Start-CloudWorkstation`, `Stop-CloudWorkstation`, `Get-CloudWorkstation`, `Reset-CloudWorkstation`, `Connect-CloudWorkstation`, `Update-CloudWorkstationAccess`, `Invoke-CloudWorkstationProbe`; mockable `Invoke-AzCli` and `Invoke-TerraformCli`.

- [ ] **Step 1: Write failing lifecycle tests**

Mock Azure and SSH. Verify `down` deallocates without deleting disks, `up` starts the existing VM, status returns `Name`, `PowerState`, `PublicIpAddress`, and `HomeDiskId`, connect opens only the requested SSH tunnel, and reset aborts when saved-plan JSON contains a home-disk deletion.

- [ ] **Step 2: Run tests to verify they fail**

Run: `Invoke-Pester -Path tests/CloudWorkstation.Tests.ps1 -Output Detailed`.
Expected: FAIL because the module and functions do not exist.

- [ ] **Step 3: Implement module functions**

Use small PowerShell wrappers around `az`/`azmcp` and Terraform. Keep external calls behind `Invoke-AzCli` and `Invoke-TerraformCli` so tests cannot touch real Azure. Require a saved plan and abort on any home-disk deletion.

- [ ] **Step 4: Run tests with coverage**

Run: `Invoke-Pester -Path tests/CloudWorkstation.Tests.ps1 -Output Detailed -CodeCoverage src/AzCloudWs/*.ps*1`.
Expected: all lifecycle tests pass with greater than 85% command coverage.

### Task 5: Operator CLI and validation gate

**Files:**
- Create: `scripts/ws.ps1`
- Create: `scripts/validation.ps1`
- Modify: `tests/CloudWorkstation.Tests.ps1`

**Interfaces:**
- Consumes: all Task 4 functions.
- Produces: `ws.ps1 up|down|status|reprovision|connect|update-access|probe` and one validation entry point for Terraform, Pester, and repository checks.

- [ ] **Step 1: Add failing CLI and validation tests**

Assert each public verb maps to exactly one lifecycle function, unknown verbs fail before Azure is called, `connect -Tunnel` forwards 127.0.0.1:47990 only, and the validation gate runs Terraform checks plus Pester with coverage.

- [ ] **Step 2: Run tests to verify they fail**

Run: `Invoke-Pester -Path tests/CloudWorkstation.Tests.ps1 -Output Detailed`.
Expected: FAIL because the CLI and validation script are missing.

- [ ] **Step 3: Implement CLI and validation gate**

Keep `ws.ps1` a thin dispatcher over the module. `validation.ps1` runs `terraform fmt -check`, `terraform validate`, all Pester tests with coverage, and `git diff --check`.

- [ ] **Step 4: Run the complete offline gate**

Run: `pwsh -NoProfile -File scripts/validation.ps1`.
Expected: exit code 0 with no resource creation and no mock bypass.

### Task 6: Owner-authorized deployment and live acceptance

**Files:**
- Create: `docs/probe-results.md`
- Modify: `README.md`
- Modify: `docs/probe-results.md` if additional evidence is collected

**Interfaces:**
- Consumes: validated Terraform root, bootstrap, CLI, and current operator SSH key/CIDR.
- Produces: running production VM and measured acceptance evidence.

- [ ] **Step 1: Deploy from the reviewed plan**

Run `terraform -chdir=infra/terraform plan -out <approved-plan>` with operator values, inspect it for home-disk deletion, then apply the same plan only after owner authorization. Record resource IDs without credentials.

- [ ] **Step 2: Verify guest configuration and storage**

Run `Get-CloudWorkstationStatus.ps1` over SSH. Require 128/512 GiB Premium SSD v2, 22,800 IOPS and 540 MB/s, AMD renderer with no software fallback, all seat brokers, and VAAPI HEVC Main10.

- [ ] **Step 3: Measure the real stream**

Pair one client and run 2560×2160@60 HEVC Main10 HDR with a usable desktop. Require zero-copy capture, approximately 60 FPS, and no sustained CPU-copy path. Save exact logs and statistics in `docs/probe-results.md`.

- [ ] **Step 4: Verify lifecycle durability**

Create a sentinel under `/home`, deallocate and start through `ws.ps1`, and verify the sentinel and pairing state survive. Finish deallocated unless the owner requests the workstation left running.

### Task 7: Baseline snapshots, Compute Gallery image, and handoff

**Files:**
- Create: `infra/terraform/recovery.tf`
- Modify: `infra/terraform/outputs.tf`
- Modify: `docs/probe-results.md`
- Modify: `README.md`
- Modify: `NEXT-SESSION-PROMPT.md`

**Interfaces:**
- Consumes: validated production VM and its two persistent disks.
- Produces: `ws-os-baseline-v1`, `ws-home-baseline-v1`, and Compute Gallery image version `ubuntu26-v710-v1` with resource IDs in outputs.

- [ ] **Step 1: Capture the baseline**

After owner approval, deallocate the VM, create both managed-disk snapshots, and publish the OS snapshot as Compute Gallery image version `ubuntu26-v710-v1`. Exclude local NVMe.

- [ ] **Step 2: Verify recovery metadata**

Require image and snapshot IDs in `terraform output`. Confirm normal reprovisioning selects `baseline_image_version_id` without touching `/home`, and full rollback writes to new disks rather than overwriting active data.

- [ ] **Step 3: Re-run all validation**

Run `pwsh -NoProfile -File scripts/validation.ps1` and `git diff --check`. Record deployment, acceptance, image, snapshot, and final deallocated state in the handoff docs.

- [ ] **Step 4: Clean temporary artifacts and verify resource state**

Delete only temporary artifacts created for this implementation. Confirm the VM is deallocated and both managed disks, snapshots, gallery image, and `/home` remain intact. No git commit or push.
