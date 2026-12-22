# AGENTS.md — az-cloud-ws

## Project Purpose

Provision and operate a single-user Azure Spot GPU development workstation (Ubuntu 24.04 + KDE Plasma 6 Wayland, NVIDIA GRID, Sunshine + Moonlight HDR10/10-bit, persistent `/home` managed disk). The operator's local client is Debian 13 Plasma Wayland with AMD RX 6700 XT (`1002:73df`) and dual HP OMEN Transcend 32 OLED monitors (HDR-capable).

## Conventions and Hard Rules

- Write scripts and the operator CLI in **cross-platform PowerShell (`pwsh`)**, using approved PowerShell verbs for functions (`Start-CloudWorkstation`, `Stop-CloudWorkstation`, `Get-CloudWorkstation`, `Reset-CloudWorkstation`, `Connect-CloudWorkstation`). Cloud-init's YAML wrapper may be minimal shell only to invoke `pwsh` or the installer `.run` binary.
- Never destroy, overwrite, or reformat the `/home` managed disk during normal operations or re-provisioning. Keep `lifecycle { prevent_destroy = true }` on `azurerm_managed_disk.home`, `delete_on_termination = false` on its attachment, and never run un-scoped `terraform destroy` for routine teardown.
- Pin external installers by version URL and SHA-256. Never switch the NVIDIA driver to `ubuntu-drivers` CUDA packages on Azure vGPU; use only the Azure-supported GRID driver for `NVadsA10_v5` with Secure Boot and vTPM disabled.
- Never place passwords, API keys, or Sunshine admin credentials in cloud-init `custom_data` or Terraform state. Sunshine's web admin is created interactively by the operator via an SSH local port forward to `127.0.0.1:47990`.
- Tests use Pester 5. Respect Pester 5 traps: one `BeforeAll` per `Describe` block, and no Markdown backtick fences inside double-quoted PowerShell here-strings. Target `> 85%` code coverage for PowerShell functions.
- Do not commit to git, push, or create cloud resources unless the user explicitly asks. Azure Spot evictions and billable resource creation are owner-gated operations.
- Consult `docs/01-design.md` and `docs/02-architecture-guide.md` before modifying behavior; update them and `docs/03-development-plan.md` when design decisions change.
