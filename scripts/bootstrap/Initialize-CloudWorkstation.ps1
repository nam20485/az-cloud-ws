$ErrorActionPreference = 'Stop'
$adminUser = 'nam20485'
$adminUid = (id -u $adminUser).Trim()
$adminHome = "/home/$adminUser"
$runtimeDir = "/run/user/$adminUid"
$downloadRoot = '/tmp/az-cloud-ws-installer'
$bootstrapSentinel = '/var/lib/az-cloud-ws/bootstrap-complete.json'

if (Test-Path $bootstrapSentinel) {
    exit 0
}

function Assert-NativeExit {
    param([Parameter(Mandatory)][string]$Step)
    if ($LASTEXITCODE -ne 0) {
        throw "$Step failed with exit code $LASTEXITCODE"
    }
}

$aptPackages = @(
    'acl',
    'build-essential',
    'ca-certificates',
    'curl',
    'dkms',
    'kde-plasma-desktop',
    'kscreen',
    'kwin-wayland',
    'libicu78',
    'linux-firmware',
    'linux-headers-azure',
    'mesa-utils',
    'mesa-va-drivers',
    'mesa-vulkan-drivers',
    'plasma-workspace',
    'plasma-session-wayland',
    'sddm',
    'seatd',
    'vainfo',
    'vulkan-tools'
)

sudo -n apt-get update
Assert-NativeExit 'apt-get update'
sudo -n apt-get install -y --no-install-recommends $aptPackages
Assert-NativeExit 'apt-get install desktop packages'
$kernelRelease = (uname -r).Trim()
sudo -n apt-get install -y --no-install-recommends "linux-headers-$kernelRelease"
Assert-NativeExit 'apt-get install kernel headers'

$downloads = @(
    @{
        Name = 'hermes_0.8.1_ubuntu26.04_amd64.deb'
        Url = 'https://github.com/Open-Pantheon/Hermes/releases/download/v0.8.1/hermes_0.8.1_ubuntu26.04_amd64.deb'
        Sha256 = '29b429f941ef2dbff12757466e6c01109e85abff5a60e95518f58480688ba182'
    },
    @{
        Name = 'hermes-kms-dkms_0.5.0-1_all.deb'
        Url = 'https://github.com/Open-Pantheon/Hermes-KMS/releases/download/v0.5.0/hermes-kms-dkms_0.5.0-1_all.deb'
        Sha256 = 'e924c52139895080d193475596742a637d844fcebd423de9a19549bc54830769'
    },
    @{
        Name = 'hermes-kms-compositor_0.5.0-1_amd64.deb'
        Url = 'https://github.com/Open-Pantheon/Hermes-KMS/releases/download/v0.5.0/hermes-kms-compositor_0.5.0-1_amd64.deb'
        Sha256 = 'ed43645f69e192606c25be0f11b003bc80a6c8c8d13534756a47037df5c0e399'
    },
    @{
        Name = 'hermes-kms-seatd_0.5.0-1_all.deb'
        Url = 'https://github.com/Open-Pantheon/Hermes-KMS/releases/download/v0.5.0/hermes-kms-seatd_0.5.0-1_all.deb'
        Sha256 = '1e2a03c176b940e115db318a464894cabad70a24b6781f4fb2560e13cdb7859c'
    },
    @{
        Name = 'powershell-7.7.1-linux-x64.tar.gz'
        Url = 'https://github.com/PowerShell/PowerShell/releases/download/v7.7.1/powershell-7.7.1-linux-x64.tar.gz'
        Sha256 = 'a65a8c81e51dbc4d4f492c737b0a0c635444107748bfb470b04819932dde79eb'
    }
)

New-Item -ItemType Directory -Force -Path $downloadRoot | Out-Null
foreach ($download in $downloads) {
    $destination = Join-Path $downloadRoot $download.Name
    Invoke-WebRequest -Uri $download.Url -OutFile $destination
    $actualHash = (Get-FileHash -Algorithm SHA256 -LiteralPath $destination).Hash.ToLowerInvariant()
    if ($actualHash -ne $download.Sha256) {
        throw "SHA-256 mismatch for $($download.Name)"
    }
    if ($download.Name.EndsWith('.deb')) {
        sudo -n apt-get install -y --no-install-recommends $destination
        Assert-NativeExit "apt-get install $($download.Name)"
    }
}

$powerShellRoot = '/opt/microsoft/powershell/7.7.1'
New-Item -ItemType Directory -Force -Path $powerShellRoot | Out-Null
sudo -n tar -xzf (Join-Path $downloadRoot 'powershell-7.7.1-linux-x64.tar.gz') -C $powerShellRoot
Assert-NativeExit 'extract PowerShell runtime'
sudo -n ln -sfn "$powerShellRoot/pwsh" /usr/bin/pwsh
Assert-NativeExit 'link pwsh'

$blacklistPath = '/etc/modprobe.d/blacklist-radeon-instinct.conf'
if (Test-Path $blacklistPath) {
    $remainingLines = Get-Content -LiteralPath $blacklistPath | Where-Object { $_ -ne 'blacklist amdgpu' }
    Set-Content -LiteralPath $blacklistPath -Value $remainingLines
}

@'
hermes_kms
'@ | Set-Content -LiteralPath '/etc/modules-load.d/hermes-kms.conf'

@'
[Unit]
ConditionPathExists=
ConditionPathExists=/usr/sbin/seatd
'@ | Set-Content -LiteralPath '/tmp/amd-v710-seatd-path.conf'
New-Item -ItemType Directory -Force -Path '/etc/systemd/system/hermes-kms-seatd@.service.d' | Out-Null
sudo -n cp /tmp/amd-v710-seatd-path.conf '/etc/systemd/system/hermes-kms-seatd@.service.d/seatd-path.conf'
Assert-NativeExit 'seatd drop-in'

@'
ACTION=="add|change", SUBSYSTEM=="drm", KERNEL=="renderD*", ATTRS{vendor}=="0x1002", ATTRS{device}=="0x7461", SYMLINK+="amd-v710-render"
'@ | Set-Content -LiteralPath '/etc/udev/rules.d/99-amd-v710-render.rules'

sudo -n usermod -aG input,video,render $adminUser
Assert-NativeExit 'usermod render groups'
sudo -n loginctl enable-linger $adminUser
Assert-NativeExit 'enable-linger'
sudo -n /usr/lib/hermes-kms/hermes-kms-setup configure --user $adminUid
Assert-NativeExit 'hermes-kms-setup configure'
@'
options hermes_kms initial_enabled=1 outputs=1 session_devices=4
'@ | Set-Content -LiteralPath '/etc/modprobe.d/hermes-kms.conf'
sudo -n dkms autoinstall
Assert-NativeExit 'dkms autoinstall'
sudo -n modprobe hermes_kms
Assert-NativeExit 'modprobe hermes_kms'
sudo -n modprobe amdgpu
Assert-NativeExit 'modprobe amdgpu'
sudo -n udevadm control --reload-rules
sudo -n udevadm trigger --subsystem-match=drm
Assert-NativeExit 'udevadm trigger'

$cloudAuthorizedKeys = @()
$cloudAuthorizedKeysPath = "$adminHome/.ssh/authorized_keys"
if (Test-Path $cloudAuthorizedKeysPath) {
    $cloudAuthorizedKeys = @(Get-Content -LiteralPath $cloudAuthorizedKeysPath | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
}

$homeDevice = '/dev/disk/azure/scsi1/lun0'
if (Test-Path $homeDevice) {
    $homeFileSystem = sudo -n blkid -o value -s TYPE $homeDevice
    $homeBlkidExit = $LASTEXITCODE
    if ($homeBlkidExit -notin 0, 2) {
        throw "blkid could not probe $homeDevice (exit $homeBlkidExit); refusing to format"
    }
    if ([string]::IsNullOrWhiteSpace($homeFileSystem)) {
        sudo -n mkfs.ext4 -F $homeDevice
        Assert-NativeExit 'mkfs.ext4 home'
        $homeSeed = '/mnt/az-cloud-ws-home-seed'
        New-Item -ItemType Directory -Force -Path $homeSeed | Out-Null
        sudo -n mount $homeDevice $homeSeed
        Assert-NativeExit 'mount home seed'
        sudo -n cp -a "$adminHome" "$homeSeed/"
        Assert-NativeExit 'seed home'
        sudo -n umount $homeSeed
        Assert-NativeExit 'umount home seed'
    }
    $homeEntry = "$homeDevice /home ext4 defaults,nofail 0 2"
    if (-not (Select-String -LiteralPath '/etc/fstab' -SimpleMatch $homeEntry -Quiet)) {
        Add-Content -LiteralPath '/etc/fstab' -Value $homeEntry
    }
    mountpoint -q /home
    if ($LASTEXITCODE -ne 0) {
        sudo -n mount /home
        Assert-NativeExit 'mount /home'
    }
}

if ($cloudAuthorizedKeys.Count -gt 0) {
    $sshDirectory = "$adminHome/.ssh"
    New-Item -ItemType Directory -Force -Path $sshDirectory | Out-Null
    $authorizedKeysPath = "$sshDirectory/authorized_keys"
    $authorizedKeys = @($cloudAuthorizedKeys)
    if (Test-Path $authorizedKeysPath) {
        $authorizedKeys += @(Get-Content -LiteralPath $authorizedKeysPath | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    }
    $authorizedKeys | Sort-Object -Unique | Set-Content -LiteralPath $authorizedKeysPath
    sudo -n chown -R "${adminUser}:${adminUser}" $sshDirectory
    sudo -n chmod 700 $sshDirectory
    sudo -n chmod 600 $authorizedKeysPath
}

$scratchDevice = '/dev/disk/azure/resource/part1'
if (Test-Path $scratchDevice) {
    $scratchFileSystem = sudo -n blkid -o value -s TYPE $scratchDevice
    $scratchBlkidExit = $LASTEXITCODE
    if ($scratchBlkidExit -notin 0, 2) {
        throw "blkid could not probe $scratchDevice (exit $scratchBlkidExit); refusing to format"
    }
    if ([string]::IsNullOrWhiteSpace($scratchFileSystem)) {
        sudo -n mkfs.ext4 -F $scratchDevice
        Assert-NativeExit 'mkfs.ext4 scratch'
    }
    New-Item -ItemType Directory -Force -Path '/mnt/scratch' | Out-Null
    $scratchEntry = "$scratchDevice /mnt/scratch ext4 defaults,nofail 0 2"
    if (-not (Select-String -LiteralPath '/etc/fstab' -SimpleMatch $scratchEntry -Quiet)) {
        Add-Content -LiteralPath '/etc/fstab' -Value $scratchEntry
    }
    mountpoint -q /mnt/scratch
    if ($LASTEXITCODE -ne 0) {
        sudo -n mount /mnt/scratch
        Assert-NativeExit 'mount /mnt/scratch'
    }
}

New-Item -ItemType Directory -Force -Path '/etc/sddm.conf.d' | Out-Null
@'
[Autologin]
User=nam20485
Session=plasma.desktop
'@ | Set-Content -LiteralPath '/etc/sddm.conf.d/10-ws-autologin.conf'
sudo -n systemctl enable sddm
Assert-NativeExit 'enable sddm'

New-Item -ItemType Directory -Force -Path '/etc/systemd/system/sddm.service.d' | Out-Null
@'
[Service]
After=hermes-kms-seatd@1.service hermes-kms-seatd@2.service hermes-kms-seatd@3.service hermes-kms-seatd@4.service
ExecStartPre=/bin/sh -c 'for node in /dev/dri/renderD*; do /usr/bin/setfacl -m u:nam20485:rw-,m::rw- "$node"; done'
'@ | Set-Content -LiteralPath '/etc/systemd/system/sddm.service.d/render-access.conf'

$kwinConfigDirectory = "$adminHome/.config/hermes-kms"
New-Item -ItemType Directory -Force -Path $kwinConfigDirectory | Out-Null
@'
enabled
'@ | Set-Content -LiteralPath "$kwinConfigDirectory/kwin-session"

$kwinDropinDirectory = "$adminHome/.config/systemd/user/plasma-kwin_wayland.service.d"
New-Item -ItemType Directory -Force -Path $kwinDropinDirectory | Out-Null
@'
[Service]
Environment=KWIN_RENDER_NODES=/dev/amd-v710-render
Environment=KWIN_DRM_DEVICES=/dev/amd-v710-render:/dev/dri/by-path/platform-hermes-kms.0-card
'@ | Set-Content -LiteralPath "$kwinDropinDirectory/render-node.conf"

$hermesConfigDirectory = "$adminHome/.config/hermes"
New-Item -ItemType Directory -Force -Path $hermesConfigDirectory | Out-Null
@'
av1_mode = 1
capture = kms
encoder = vaapi
hevc_mode = 3
virtual_display_backend = hermes_kms
hermes_kms_plasma_gpu_pairing = enabled
min_log_level = info
'@ | Set-Content -LiteralPath "$hermesConfigDirectory/hermes.conf"

@'
{
  "apps": [
    {
      "allow-client-commands": false,
      "force-virtual-display": true,
      "image-path": "desktop.png",
      "name": "Desktop",
      "uuid": "323F0985-650E-E903-7C00-D7D34A1F74B3",
      "virtual-display": true,
      "virtual-display-layout": "exclusive"
    }
  ],
  "env": {
    "PATH": "$(PATH):$(HOME)/.local/bin"
  },
  "version": 7
}
'@ | Set-Content -LiteralPath "$hermesConfigDirectory/apps.json"

sudo -n chown -R "${adminUser}:${adminUser}" "$adminHome/.config"
Assert-NativeExit 'chown config'
sudo -u $adminUser env XDG_RUNTIME_DIR=$runtimeDir systemctl --user daemon-reload
Assert-NativeExit 'user daemon-reload'
sudo -u $adminUser env XDG_RUNTIME_DIR=$runtimeDir systemctl --user enable hermes
Assert-NativeExit 'enable hermes'
sudo -n systemctl daemon-reload
Assert-NativeExit 'daemon-reload'
$hermesEnabled = sudo -u $adminUser env XDG_RUNTIME_DIR=$runtimeDir systemctl --user is-enabled hermes
if ($hermesEnabled -notmatch 'enabled') {
    throw 'Hermes user service is not enabled after bootstrap'
}

New-Item -ItemType Directory -Force -Path (Split-Path -Parent $bootstrapSentinel) | Out-Null
@'
{"complete":true}
'@ | Set-Content -LiteralPath $bootstrapSentinel
sudo -n systemctl reboot
