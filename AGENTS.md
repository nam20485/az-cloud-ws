# AGENTS.md — az-cloud-ws

## Project Purpose

Provision and operate a single-user Azure Spot GPU development workstation (Ubuntu 24.04 + KDE Plasma 6 Wayland, NVIDIA GRID, Sunshine + Moonlight HDR10/10-bit, persistent `/home` managed disk). The operator's local client is Debian 13 Plasma Wayland with AMD RX 6700 XT (`1002:73df`) and dual HP OMEN Transcend 32 OLED monitors (HDR-capable).

## Conventions and Hard Rules

- Never use **Flatpak** or **Snap** packages or sandboxes anywhere in this project (local client, remote VM, scripts, docs, or tests). Install host-native packages (`.deb`/`apt`) or verified official standalone binaries (e.g. AppImage or upstream tarball).
- Write scripts and the operator CLI in **cross-platform PowerShell (`pwsh`)**, using approved PowerShell verbs for functions (`Start-CloudWorkstation`, `Stop-CloudWorkstation`, `Get-CloudWorkstation`, `Reset-CloudWorkstation`, `Connect-CloudWorkstation`). Cloud-init's YAML wrapper may be minimal shell only to invoke `pwsh` or the installer `.run` binary.
- Never destroy, overwrite, or reformat the `/home` managed disk during normal operations or re-provisioning. Keep `lifecycle { prevent_destroy = true }` on `azurerm_managed_disk.home`, `delete_on_termination = false` on its attachment, and never run un-scoped `terraform destroy` for routine teardown.
- Pin external installers by version URL and SHA-256. Never switch the NVIDIA driver to `ubuntu-drivers` CUDA packages on Azure vGPU; use only the Azure-supported GRID driver for `NVadsA10_v5` with Secure Boot and vTPM disabled.
- Never place passwords, API keys, or Sunshine admin credentials in cloud-init `custom_data` or Terraform state. Sunshine's web admin is created interactively by the operator via an SSH local port forward to `127.0.0.1:47990`.
- Tests use Pester 5. Respect Pester 5 traps: one `BeforeAll` per `Describe` block, and no Markdown backtick fences inside double-quoted PowerShell here-strings. Target `> 85%` code coverage for PowerShell functions.
- Do not commit to git, push, or create cloud resources unless the user explicitly asks. Azure Spot evictions and billable resource creation are owner-gated operations.
- Consult `docs/01-design.md` and `docs/02-architecture-guide.md` before modifying behavior; update them and `docs/03-development-plan.md` when design decisions change.

## Local Azure Tooling (Operator Machine)

Two Azure CLIs are installed and authenticated to the operator's **Azure for Students** subscription (`16b01b89-c64e-4261-8a5c-42b5e6786cc8`, tenant `02728de0-6dff-4b1e-a23f-08aa712967ea`, account `nmiller217@gmail.com`). Azure CLI (`az`) is **not** installed — do not run `az ...` commands without installing it first.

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

- Default to read-only commands (`list`, `get`, `--learn`, best-practice lookups). Resource creation, modification, deletion, and Spot evictions remain owner-gated per the rules above.
- This subscription is **Azure for Students**: check `NVadsA10_v5` Spot quota via `azmcp quota usage` before attempting provisioning (student subscriptions often have 0 GPU Spot quota).
