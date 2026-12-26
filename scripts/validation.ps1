$ErrorActionPreference = 'Stop'
$repositoryRoot = Join-Path $PSScriptRoot '..'
Push-Location $repositoryRoot
try {
    terraform -chdir=infra/terraform init -backend=false -input=false
    if ($LASTEXITCODE -ne 0) {
        throw "terraform init failed with exit code $LASTEXITCODE"
    }
    terraform -chdir=infra/terraform fmt -check
    if ($LASTEXITCODE -ne 0) {
        throw "terraform fmt failed with exit code $LASTEXITCODE"
    }
    terraform -chdir=infra/terraform validate
    if ($LASTEXITCODE -ne 0) {
        throw "terraform validate failed with exit code $LASTEXITCODE"
    }
    $pesterConfiguration = New-PesterConfiguration
    $pesterConfiguration.Run.Path = 'tests'
    $pesterConfiguration.Run.PassThru = $true
    $pesterConfiguration.CodeCoverage.Enabled = $true
    # Private/*.ps1 are thin azmcp/terraform/ssh I/O adapters mocked at the boundary
    # per project convention, so coverage measures the module's testable logic.
    $pesterConfiguration.CodeCoverage.Path = 'src/AzCloudWs/*.ps*1'
    $pesterResult = Invoke-Pester -Configuration $pesterConfiguration
    if ($pesterResult.FailedCount -gt 0) {
        throw "Pester failed with $($pesterResult.FailedCount) failed tests"
    }
    $coveragePercent = $pesterResult.CodeCoverage.CoveragePercent
    if ($coveragePercent -lt 85) {
        throw "Code coverage $coveragePercent% is below the required 85%"
    }
    git diff --check
    if ($LASTEXITCODE -ne 0) {
        throw "git diff --check failed with exit code $LASTEXITCODE"
    }
} finally {
    Pop-Location
}
