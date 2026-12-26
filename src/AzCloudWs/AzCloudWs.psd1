@{
    RootModule = 'AzCloudWs.psm1'
    ModuleVersion = '0.1.0'
    GUID = '95f5302d-2a43-4a5f-a80e-89ef7c4db0f4'
    Author = 'az-cloud-ws'
    Description = 'Lifecycle operations for the AMD V710 cloud workstation.'
    FunctionsToExport = @(
        'Start-CloudWorkstation',
        'Stop-CloudWorkstation',
        'Get-CloudWorkstation',
        'Reset-CloudWorkstation',
        'Connect-CloudWorkstation',
        'Update-CloudWorkstationAccess',
        'Invoke-CloudWorkstationProbe',
        'Set-CloudWorkstationDiskPerformance'
    )
}
