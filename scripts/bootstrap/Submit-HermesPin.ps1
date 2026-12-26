param(
    [string]$Pin = '',
    [string]$RequestId
)

$ErrorActionPreference = 'Stop'
$password = [guid]::NewGuid().ToString('N')
hermes --creds admin $password | Out-Null
systemctl --user restart hermes
for ($attempt = 0; $attempt -lt 30; $attempt++) {
    try {
        $tcpClient = [System.Net.Sockets.TcpClient]::new()
        $tcpClient.Connect('127.0.0.1', 47990)
        $tcpClient.Dispose()
        break
    } catch {
        Start-Sleep -Seconds 1
    }
}

$session = New-Object Microsoft.PowerShell.Commands.WebRequestSession
$loginBody = @{ username = 'admin'; password = $password } | ConvertTo-Json
Invoke-RestMethod -Uri 'https://127.0.0.1:47990/api/login' -Method Post -Body $loginBody -ContentType 'application/json' -WebSession $session -SkipCertificateCheck | Out-Null
Write-Output 'Admin session established.'

if (-not $Pin) {
    $pinFile = '/tmp/hermes-probe-pin.txt'
    Remove-Item -Force -ErrorAction SilentlyContinue $pinFile
    for ($attempt = 0; $attempt -lt 300; $attempt++) {
        if (Test-Path $pinFile) {
            $submittedPin = (Get-Content -Raw $pinFile).Trim()
            if ($submittedPin) {
                $Pin = $submittedPin
                break
            }
        }
        Start-Sleep -Seconds 1
    }
}
if (-not $Pin) {
    throw 'Timed out waiting for a new Moonlight PIN'
}

$pending = Invoke-RestMethod -Uri 'https://127.0.0.1:47990/api/pin/pending' -WebSession $session -SkipCertificateCheck
Write-Output ($pending | ConvertTo-Json -Depth 5)

if (-not $RequestId) {
    $candidate = $pending.requests | Select-Object -First 1
    if ($candidate.request_id) {
        $RequestId = $candidate.request_id
    } elseif ($candidate.id) {
        $RequestId = $candidate.id
    }
}
if (-not $RequestId) {
    throw 'No pending pairing request ID was available'
}

$pinBody = @{
    pin = $Pin
    name = 'AMD V710 Probe Moonlight'
    request_id = $RequestId
} | ConvertTo-Json

Invoke-RestMethod -Uri 'https://127.0.0.1:47990/api/pin' -Method Post -WebSession $session -Body $pinBody -ContentType 'application/json' -SkipCertificateCheck | Out-Null
Write-Output 'PIN accepted.'
