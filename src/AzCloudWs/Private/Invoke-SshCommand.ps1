function Invoke-SshCommand {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$PublicIpAddress,
        [Parameter(Mandatory)]
        [string]$Command,
        [string]$AdminUser = 'nam20485'
    )

    $output = & ssh -o BatchMode=yes -o ConnectTimeout=10 "$AdminUser@$PublicIpAddress" $Command 2>&1
    if ($LASTEXITCODE -ne 0) {
        throw "SSH failed with exit code $LASTEXITCODE`: $output"
    }
    return $output
}
