function Set-CloudWorkstationDiskPerformance {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$DiskName,
        [string]$ResourceGroup = $script:AzCloudWsConfig.ResourceGroup,
        [int]$Iops = 22800,
        [int]$ThroughputMbps = 540
    )

    $subscriptionId = $env:AZURE_SUBSCRIPTION_ID
    if (-not $subscriptionId) {
        throw 'AZURE_SUBSCRIPTION_ID is required'
    }
    $uri = "https://management.azure.com/subscriptions/$subscriptionId/resourceGroups/$ResourceGroup/providers/Microsoft.Compute/disks/$DiskName`?api-version=2024-03-02"
    $headers = @{
        Authorization = "Bearer $(Get-AzureAccessToken)"
    }
    $body = @{
        properties = @{
            diskIOPSReadWrite = $Iops
            diskMBpsReadWrite = $ThroughputMbps
        }
    } | ConvertTo-Json -Depth 4
    Invoke-RestMethod -Method Patch -Uri $uri -Headers $headers -Body $body -ContentType 'application/json'
}
