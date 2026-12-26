function Get-AzureAccessToken {
    [CmdletBinding()]
    param()
    azd auth token --scope https://management.azure.com/.default
}
