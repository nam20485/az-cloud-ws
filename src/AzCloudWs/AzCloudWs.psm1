$script:AzCloudWsConfig = @{
    VmName = 'wsprod-vm'
    ResourceGroup = 'rg-wsprod'
    TerraformRoot = Join-Path $PSScriptRoot '../../infra/terraform'
}

. (Join-Path $PSScriptRoot 'Private/Invoke-AzCli.ps1')
. (Join-Path $PSScriptRoot 'Private/Invoke-TerraformCli.ps1')
. (Join-Path $PSScriptRoot 'Private/Invoke-SshCommand.ps1')
. (Join-Path $PSScriptRoot 'Private/Get-AzureAccessToken.ps1')
. (Join-Path $PSScriptRoot 'Set-CloudWorkstationDiskPerformance.ps1')

function Start-CloudWorkstation {
    [CmdletBinding()]
    param()
    Invoke-AzCli -Arguments @(
        'compute', 'vm', 'power-state',
        '--vm-name', $script:AzCloudWsConfig.VmName,
        '--resource-group', $script:AzCloudWsConfig.ResourceGroup,
        '--power-action', 'start'
    ) | Out-Null
}

function Stop-CloudWorkstation {
    [CmdletBinding()]
    param()
    Invoke-AzCli -Arguments @(
        'compute', 'vm', 'power-state',
        '--vm-name', $script:AzCloudWsConfig.VmName,
        '--resource-group', $script:AzCloudWsConfig.ResourceGroup,
        '--power-action', 'deallocate'
    ) | Out-Null
}

function Get-CloudWorkstation {
    [CmdletBinding()]
    param()
    $response = Invoke-AzCli -Arguments @(
        'compute', 'vm', 'get',
        '--vm-name', $script:AzCloudWsConfig.VmName,
        '--resource-group', $script:AzCloudWsConfig.ResourceGroup,
        '--instance-view'
    ) | ConvertFrom-Json
    $outputs = Invoke-TerraformCli -WorkingDirectory $script:AzCloudWsConfig.TerraformRoot -Arguments @('output', '-json') | ConvertFrom-Json
    [pscustomobject]@{
        Name = $response.results.Vm.name
        PowerState = $response.results.InstanceView.powerState
        PublicIpAddress = $outputs.public_ip_address.value
        HomeDiskId = $outputs.home_disk_id.value
    }
}

function Reset-CloudWorkstation {
    [CmdletBinding()]
    param(
        [string]$PlanPath = (Join-Path $script:AzCloudWsConfig.TerraformRoot 'terraform.tfplan')
    )

    Invoke-TerraformCli -WorkingDirectory $script:AzCloudWsConfig.TerraformRoot -Arguments @('plan', '-replace=azurerm_linux_virtual_machine.ws', '-out', $PlanPath) | Out-Null
    $plan = Invoke-TerraformCli -WorkingDirectory $script:AzCloudWsConfig.TerraformRoot -Arguments @('show', '-json', $PlanPath) | ConvertFrom-Json
    $homeChange = $plan.resource_changes | Where-Object { $_.address -eq 'azurerm_managed_disk.home' }
    if ($homeChange -and ($homeChange.change.actions -contains 'delete')) {
        throw 'Refusing to apply a plan that includes home disk deletion'
    }
    Invoke-TerraformCli -WorkingDirectory $script:AzCloudWsConfig.TerraformRoot -Arguments @('apply', $PlanPath) | Out-Null
}

function Connect-CloudWorkstation {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$PublicIpAddress,
        [string]$AdminUser = 'nam20485',
        [switch]$Tunnel
    )

    $sshArguments = @('-o', 'BatchMode=yes', '-o', 'ConnectTimeout=10')
    if ($Tunnel) {
        $sshArguments += @('-N', '-L', '127.0.0.1:47990:127.0.0.1:47990')
    }
    $sshArguments += "$AdminUser@$PublicIpAddress"
    Start-Process -FilePath 'ssh' -ArgumentList ($sshArguments -join ' ')
}

function Update-CloudWorkstationAccess {
    # Applies a runtime NSG override only; local.auto.tfvars stays the source of
    # truth, so the next reprovision re-applies the tfvars CIDR. Re-run this after
    # reprovisioning if the operator IP changed.
    [CmdletBinding()]
    param()
    $publicIp = (Invoke-RestMethod -Uri 'https://api.ipify.org').Trim()
    if ($publicIp -notmatch '^\d{1,3}(\.\d{1,3}){3}$') {
        throw "Invalid public IP address returned: $publicIp"
    }
    $cidr = "$publicIp/32"
    $planPath = Join-Path $script:AzCloudWsConfig.TerraformRoot 'update-access.tfplan'
    Invoke-TerraformCli -WorkingDirectory $script:AzCloudWsConfig.TerraformRoot -Arguments @(
        'plan',
        '-target=azurerm_network_security_group.ws',
        '-var', "allowed_source_cidrs=[`"$cidr`"]",
        '-out', $planPath
    ) | Out-Null
    $plan = Invoke-TerraformCli -WorkingDirectory $script:AzCloudWsConfig.TerraformRoot -Arguments @('show', '-json', $planPath) | ConvertFrom-Json
    $homeChange = $plan.resource_changes | Where-Object { $_.address -eq 'azurerm_managed_disk.home' }
    if ($homeChange -and ($homeChange.change.actions -contains 'delete')) {
        throw 'Refusing to apply a plan that includes home disk deletion'
    }
    Invoke-TerraformCli -WorkingDirectory $script:AzCloudWsConfig.TerraformRoot -Arguments @('apply', $planPath) | Out-Null
}

function Invoke-CloudWorkstationProbe {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$PublicIpAddress,
        [string]$AdminUser = 'nam20485'
    )

    Invoke-SshCommand -PublicIpAddress $PublicIpAddress -AdminUser $AdminUser -Command 'pwsh -NoProfile -File /opt/az-cloud-ws/Get-CloudWorkstationStatus.ps1'
}
