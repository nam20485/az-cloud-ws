Describe 'Terraform production contract' {
    BeforeAll {
        $script:TerraformRoot = Join-Path $PSScriptRoot '..'
        $script:TerraformRoot = Join-Path $script:TerraformRoot 'infra/terraform'
        function Get-TerraformText {
            param([string]$RelativePath)
            $path = Join-Path $script:TerraformRoot $RelativePath
            if (Test-Path $path) {
                return Get-Content -Raw $path
            }
            return ''
        }
    }

    It 'pins the AzureRM provider to 4.81.0' {
        Get-TerraformText 'versions.tf' | Should -Match '4\.81\.0'
    }

    It 'defaults to eastus and the validated V710 SKU' {
        Get-TerraformText 'variables.tf' | Should -Match 'default\s*=\s*"eastus"'
        Get-TerraformText 'variables.tf' | Should -Match 'Standard_NV12ads_V710_v5'
    }

    It 'uses Premium SSD v2 home and Premium LRS OS disks' {
        $content = (Get-TerraformText 'storage.tf') + (Get-TerraformText 'compute.tf')
        $content | Should -Match 'storage_account_type\s*=\s*"PremiumV2_LRS"'
        $content | Should -Match 'storage_account_type\s*=\s*"Premium_LRS"'
        $content | Should -Match 'disk_iops_read_write\s*=\s*var.disk_iops'
        $content | Should -Match 'disk_mbps_read_write\s*=\s*var.disk_throughput_mbps'
        $content | Should -Match 'disk_size_gb\s*=\s*var.os_disk_size_gb'
        $content | Should -Match 'disk_size_gb\s*=\s*var.home_disk_size_gb'
        Get-TerraformText 'variables.tf' | Should -Match 'default\s*=\s*22800'
        Get-TerraformText 'variables.tf' | Should -Match 'default\s*=\s*540'
        Get-TerraformText 'variables.tf' | Should -Match 'default\s*=\s*1024'
        Get-TerraformText 'variables.tf' | Should -Match 'default\s*=\s*512'
    }

    It 'protects the home disk and its attachment' {
        $content = (Get-TerraformText 'storage.tf') + (Get-TerraformText 'compute.tf')
        $content | Should -Match 'prevent_destroy\s*=\s*true'
        $content | Should -Match 'resource "azurerm_virtual_machine_data_disk_attachment" "home"'
        $content | Should -Not -Match 'delete_on_termination'
    }

    It 'does not expose Hermes UI or public network access' {
        $content = Get-TerraformText 'network.tf'
        $content | Should -Not -Match 'destination_port_range\s*=\s*"47990"'
        $content | Should -Not -Match '0\.0\.0\.0/0'
        $content | Should -Match '48010'
        Get-TerraformText 'variables.tf' | Should -Match 'cidrnetmask\(cidr\)\s*==\s*"255\.255\.255\.255"'
    }

    It 'uses Spot deallocation with Secure Boot and vTPM disabled' {
        $content = Get-TerraformText 'compute.tf'
        $content | Should -Match 'priority\s*=\s*"Spot"'
        $content | Should -Match 'eviction_policy\s*=\s*"Deallocate"'
        $content | Should -Match 'secure_boot_enabled\s*=\s*false'
        $content | Should -Match 'vtpm_enabled\s*=\s*false'
    }

    It 'uses Azure CLI authentication with tenant and subscription' {
        $content = (Get-TerraformText 'versions.tf') + (Get-TerraformText 'variables.tf')
        $content | Should -Match 'use_oidc\s*=\s*false'
        $content | Should -Match 'use_cli\s*=\s*true'
        $content | Should -Match 'subscription_id'
        $content | Should -Match 'tenant_id'
    }

    It 'supports baseline image selection and exports the image version' {
        $content = (Get-TerraformText 'compute.tf') + (Get-TerraformText 'storage.tf')
        $content | Should -Match 'source_image_id\s*=\s*var.baseline_image_version_id\s*!=\s*""\s*\?\s*var.baseline_image_version_id\s*:\s*null'
        $content | Should -Match 'prevent_destroy\s*=\s*true'
        Get-TerraformText 'outputs.tf' | Should -Match 'output "baseline_image_version_id"'
    }

    It 'pins the fallback marketplace image to the verified probe version' {
        Get-TerraformText 'compute.tf' | Should -Match 'version\s*=\s*"26\.04\.202612130"'
        Get-TerraformText 'compute.tf' | Should -Not -Match 'version\s*=\s*"latest"'
    }

    It 'captures OS and home snapshots from independent managed disks' {
        $content = Get-TerraformText 'recovery.tf'
        $content | Should -Match 'resource "azurerm_snapshot" "os_baseline"'
        $content | Should -Match 'resource "azurerm_snapshot" "home_baseline"'
        $content | Should -Match 'name\s*=\s*"ws-os-baseline-v1"'
        $content | Should -Match 'name\s*=\s*"ws-home-baseline-v1"'
        $content | Should -Match 'create_option\s*=\s*"Copy"'
        $content | Should -Not -Match 'source_uri\s*=\s*azurerm_linux_virtual_machine\.ws\.os_disk\[0\]\.id'
        $content | Should -Match 'resourceGroups/\$\{upper\(azurerm_resource_group\.rg\.name\)\}'
        $content | Should -Match 'depends_on\s*=\s*\[azurerm_linux_virtual_machine\.ws\]'
        $content | Should -Match 'source_uri\s*=\s*azurerm_managed_disk\.home\.id'
        $content | Should -Match 'resource "azurerm_snapshot" "home_baseline" \{[\s\S]*?incremental_enabled\s*=\s*true'
    }

    It 'gates baseline capture until explicitly enabled' {
        Get-TerraformText 'variables.tf' | Should -Match 'variable "enable_baseline_capture"'
        Get-TerraformText 'variables.tf' | Should -Match 'variable "enable_baseline_capture" \{[\s\S]*?default\s*=\s*false'
        Get-TerraformText 'recovery.tf' | Should -Match 'count\s*=\s*var\.enable_baseline_capture\s*\?\s*1\s*:\s*0'
        Get-TerraformText 'recovery.tf' | Should -Match 'moved\s*\{'
    }

    It 'publishes the OS snapshot as a Compute Gallery image' {
        $content = Get-TerraformText 'recovery.tf'
        $content | Should -Match 'resource "azurerm_shared_image_gallery" "recovery"'
        $content | Should -Match 'name\s*=\s*"\$\{var\.name_prefix\}_recovery"'
        $content | Should -Match 'resource "azurerm_shared_image" "baseline"'
        $content | Should -Match 'resource "azurerm_shared_image_version" "baseline"'
        $content | Should -Match 'name\s*=\s*"ubuntu26-v710-v1"'
        $content | Should -Match 'os_type\s*=\s*"Linux"'
        $content | Should -Match 'identifier\s*\{'
        $content | Should -Match 'publisher\s*=\s*"az-cloud-ws"'
        $content | Should -Match 'offer\s*=\s*"ubuntu26"'
        $content | Should -Match 'sku\s*=\s*"v710-v1"'
        $content | Should -Match 'os_disk_snapshot_id\s*=\s*azurerm_snapshot\.os_baseline\[0\]\.id'
        $content | Should -Match 'name\s*=\s*"1\.0\.0"'
        $content | Should -Match 'storage_account_type\s*=\s*"Standard_LRS"'
    }

    It 'exports the snapshot and gallery image resource IDs' {
        $content = Get-TerraformText 'outputs.tf'
        $content | Should -Match 'output "os_snapshot_id"'
        $content | Should -Match 'output "home_snapshot_id"'
        $content | Should -Match 'output "baseline_image_version_id"'
    }

    It 'provides a plan-ready example tfvars with required variables' {
        $example = Get-TerraformText 'terraform.tfvars.example'
        $example | Should -Match 'azure_subscription_id'
        $example | Should -Match 'azure_tenant_id'
    }

    It 'keeps rollback disks new and disabled unless requested' {
        $content = (Get-TerraformText 'recovery.tf') + (Get-TerraformText 'variables.tf')
        $content | Should -Match 'enable_rollback_disks'
        $content | Should -Match 'default\s*=\s*false'
        $content | Should -Match 'count\s*=\s*var\.enable_rollback_disks\s*&&\s*var\.enable_baseline_capture\s*\?\s*1\s*:\s*0'
        $content | Should -Match 'resource "azurerm_managed_disk" "os_rollback"'
        $content | Should -Match 'resource "azurerm_managed_disk" "home_rollback"'
        $content | Should -Match 'create_option\s*=\s*"Copy"'
        $content | Should -Match 'source_resource_id\s*=\s*azurerm_snapshot\.os_baseline\[0\]\.id'
        $content | Should -Match 'source_resource_id\s*=\s*azurerm_snapshot\.home_baseline\[0\]\.id'
        Get-TerraformText 'variables.tf' | Should -Match 'enable_rollback_disks requires enable_baseline_capture'
    }
}
