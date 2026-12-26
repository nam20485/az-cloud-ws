$ErrorActionPreference = 'Stop'
$password = [guid]::NewGuid().ToString('N')
hermes --creds admin $password | Out-Null
systemctl --user restart hermes
for ($attempt = 0; $attempt -lt 45; $attempt++) {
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

$clients = Invoke-RestMethod -Uri 'https://127.0.0.1:47990/api/clients/list' -WebSession $session -SkipCertificateCheck
$device = $clients.named_certs | Where-Object { $_.name -eq 'AMD V710 Probe Moonlight' } | Select-Object -Last 1
if (-not $device) {
    throw 'The newly paired AMD V710 device was not found'
}

$body = @{
    uuid = $device.uuid
    name = $device.name
    display_mode = $device.display_mode
    do = $device.do
    undo = $device.undo
    perm = ($device.perm -bor 67108864)
    enable_legacy_ordering = $true
    allow_client_commands = $true
    always_use_virtual_display = $true
    allow_direct_internet = $true
} | ConvertTo-Json -Depth 10

$result = Invoke-RestMethod -Uri 'https://127.0.0.1:47990/api/clients/update' -Method Post -WebSession $session -Body $body -ContentType 'application/json' -SkipCertificateCheck
if (-not $result.status) {
    throw 'Hermes rejected the Direct Internet update'
}
Write-Output 'Direct Internet enabled for the AMD V710 device.'
