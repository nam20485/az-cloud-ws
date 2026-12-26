$ErrorActionPreference = 'Stop'
$env:XDG_RUNTIME_DIR = "/run/user/$(id -u)"
$env:WAYLAND_DISPLAY = 'wayland-0'

Write-Output '=== KWin renderer ==='
$renderer = eglinfo -B 2>&1 | Out-String
Write-Output $renderer
if ($renderer -match 'llvmpipe|softpipe|swrast|falling back to sw') {
    throw 'Software rendering detected; AMD GPU composition is required.'
}
if ($renderer -notmatch 'AMD|Radeon') {
    throw 'AMD Radeon renderer was not reported by EGL.'
}

Write-Output '=== VAAPI ==='
$renderDevice = readlink -f /dev/amd-v710-render
$vaapi = vainfo --display drm --device $renderDevice 2>&1 | Out-String
Write-Output $vaapi
if ($vaapi -notmatch 'radeonsi') {
    throw 'VAAPI is not using the AMD radeonsi driver.'
}
if ($vaapi -notmatch 'VAProfileHEVCMain10') {
    throw 'HEVC Main10 VAAPI support was not reported.'
}

Write-Output '=== Hermes-KMS seat brokers ==='
systemctl is-active hermes-kms-seatd@1 hermes-kms-seatd@2 hermes-kms-seatd@3 hermes-kms-seatd@4
Write-Output '=== Hermes ==='
systemctl --user is-active hermes
pgrep -a -x hermes
Write-Output '=== Listeners ==='
ss -ltn
