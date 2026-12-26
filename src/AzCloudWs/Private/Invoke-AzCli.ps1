function Invoke-AzCli {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string[]]$Arguments,
        [string]$WorkingDirectory
    )

    $environmentFile = Join-Path $HOME '.config/environment.d/60-azure.conf'
    if (Test-Path $environmentFile) {
        foreach ($line in Get-Content -LiteralPath $environmentFile) {
            if ($line -match '^(AZURE_TOKEN_CREDENTIALS|AZURE_TENANT_ID|AZURE_SUBSCRIPTION_ID)=(.*)$') {
                [Environment]::SetEnvironmentVariable($matches[1], $matches[2])
            }
        }
    }

    $executable = Join-Path $HOME '.local/bin/azmcp'
    if (-not (Get-Command $executable -ErrorAction SilentlyContinue)) {
        throw "azmcp was not found at $executable"
    }

    $output = if ($WorkingDirectory) {
        Push-Location $WorkingDirectory
        try {
            & $executable @Arguments 2>&1
        } finally {
            Pop-Location
        }
    } else {
        & $executable @Arguments 2>&1
    }
    if ($LASTEXITCODE -ne 0) {
        throw "azmcp failed with exit code $LASTEXITCODE`: $output"
    }
    return $output
}
