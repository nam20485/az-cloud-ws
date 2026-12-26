[CmdletBinding()]
param(
    [Parameter(Mandatory, Position = 0)]
    [ValidateSet('up', 'down', 'status', 'reprovision', 'connect', 'update-access', 'probe')]
    [string]$Action,
    [switch]$Tunnel,
    [string]$PublicIpAddress,
    [string]$PlanPath
)

Import-Module (Join-Path $PSScriptRoot '../src/AzCloudWs/AzCloudWs.psd1')

switch ($Action) {
    'up' {
        Start-CloudWorkstation
    }
    'down' {
        Stop-CloudWorkstation
    }
    'status' {
        Get-CloudWorkstation
    }
    'reprovision' {
        $parameters = @{}
        if ($PlanPath) {
            $parameters.PlanPath = $PlanPath
        }
        Reset-CloudWorkstation @parameters
    }
    'connect' {
        if (-not $PublicIpAddress) {
            $PublicIpAddress = (Get-CloudWorkstation).PublicIpAddress
        }
        Connect-CloudWorkstation -PublicIpAddress $PublicIpAddress -Tunnel:$Tunnel
    }
    'update-access' {
        Update-CloudWorkstationAccess
    }
    'probe' {
        if (-not $PublicIpAddress) {
            $PublicIpAddress = (Get-CloudWorkstation).PublicIpAddress
        }
        Invoke-CloudWorkstationProbe -PublicIpAddress $PublicIpAddress
    }
}
