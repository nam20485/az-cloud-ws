function Invoke-TerraformCli {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string[]]$Arguments,
        [Parameter(Mandatory)]
        [string]$WorkingDirectory
    )

    if (-not (Get-Command terraform -ErrorAction SilentlyContinue)) {
        throw 'terraform was not found on PATH'
    }

    Push-Location $WorkingDirectory
    try {
        $output = & terraform @Arguments 2>&1
        if ($LASTEXITCODE -ne 0) {
            throw "terraform failed with exit code $LASTEXITCODE`: $output"
        }
        return $output
    } finally {
        Pop-Location
    }
}
