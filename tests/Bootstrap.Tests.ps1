Describe 'Cloud workstation bootstrap' {
    BeforeAll {
        $script:RepoRoot = Join-Path $PSScriptRoot '..'
        function Get-RepoText {
            param([string]$RelativePath)
            $path = Join-Path $script:RepoRoot $RelativePath
            if (Test-Path $path) {
                return Get-Content -Raw $path
            }
            return ''
        }
        $script:CloudInit = Get-RepoText 'infra/cloud-init/cloud-config.yaml.tftpl'
        $script:Bootstrap = Get-RepoText 'scripts/bootstrap/Initialize-CloudWorkstation.ps1'
        $script:Status = Get-RepoText 'scripts/bootstrap/Get-CloudWorkstationStatus.ps1'
    }

    It 'installs the pinned PowerShell runtime before invoking bootstrap' {
        $script:CloudInit | Should -Match 'powershell-7\.7\.1-linux-x64\.tar\.gz'
        $script:CloudInit | Should -Match 'a65a8c81e51dbc4d4f492c737b0a0c635444107748bfb470b04819932dde79eb'
        $script:CloudInit | Should -Match 'libicu78'
        $script:CloudInit | Should -Match '(?s)Install-CloudWorkstationRuntime\.sh.*?runcmd:.*?Initialize-CloudWorkstation\.ps1'
    }

    It 'installs the guest acceptance probe with cloud-init' {
        $script:CloudInit | Should -Match '/opt/az-cloud-ws/Get-CloudWorkstationStatus\.ps1'
        $script:CloudInit | Should -Match '\$\{status_script_b64\}'
        $compute = Get-RepoText 'infra/terraform/compute.tf'
        $compute | Should -Match 'status_script_b64\s*=\s*base64encode\(file\("\$\{path\.module\}/\.\./\.\./scripts/bootstrap/Get-CloudWorkstationStatus\.ps1"\)\)'
    }

    It 'uses Ubuntu 26.04 runtime and Wayland package names' {
        $script:CloudInit | Should -Match 'libicu78'
        $script:CloudInit | Should -Not -Match 'libicu74'
        $script:Bootstrap | Should -Match "'libicu78'"
        $script:Bootstrap | Should -Match "'plasma-workspace'"
        $script:Bootstrap | Should -Match "'plasma-session-wayland'"
        $script:Bootstrap | Should -Not -Match 'libicu74|plasma-workspace-wayland'
    }

    It 'delivers the pairing and direct Internet helpers with cloud-init' {
        $script:CloudInit | Should -Match '/opt/az-cloud-ws/Submit-HermesPin\.ps1'
        $script:CloudInit | Should -Match '/opt/az-cloud-ws/Enable-HermesDirectInternet\.ps1'
        $script:CloudInit | Should -Match '\$\{pin_script_b64\}'
        $script:CloudInit | Should -Match '\$\{direct_internet_script_b64\}'
        $compute = Get-RepoText 'infra/terraform/compute.tf'
        $compute | Should -Match 'pin_script_b64'
        $compute | Should -Match 'direct_internet_script_b64'
    }

    It 'persists render-node access before SDDM starts' {
        $script:Bootstrap | Should -Match 'sddm\.service\.d/render-access\.conf'
        $script:Bootstrap | Should -Match 'After=hermes-kms-seatd@'
        $script:Bootstrap | Should -Match 'setfacl -m'
    }

    It 'pins every external installer by URL and SHA-256' {
        $script:Bootstrap | Should -Match 'hermes_0\.8\.1_ubuntu26\.04_amd64\.deb'
        $script:Bootstrap | Should -Match '29b429f941ef2dbff12757466e6c01109e85abff5a60e95518f58480688ba182'
        $script:Bootstrap | Should -Match 'hermes-kms-dkms_0\.5\.0-1_all\.deb'
        $script:Bootstrap | Should -Match 'e924c52139895080d193475596742a637d844fcebd423de9a19549bc54830769'
        $script:Bootstrap | Should -Match 'hermes-kms-compositor_0\.5\.0-1_amd64\.deb'
        $script:Bootstrap | Should -Match 'ed43645f69e192606c25be0f11b003bc80a6c8c8d13534756a47037df5c0e399'
        $script:Bootstrap | Should -Match 'hermes-kms-seatd_0\.5\.0-1_all\.deb'
        $script:Bootstrap | Should -Match '1e2a03c176b940e115db318a464894cabad70a24b6781f4fb2560e13cdb7859c'
        $script:Bootstrap | Should -Match 'powershell-7\.7\.1-linux-x64\.tar\.gz'
        $script:Bootstrap | Should -Match 'a65a8c81e51dbc4d4f492c737b0a0c635444107748bfb470b04819932dde79eb'
    }

    It 'removes only the cloud image AMD blacklist entry and installs firmware' {
        $script:Bootstrap | Should -Match 'blacklist-radeon-instinct\.conf'
        $script:Bootstrap | Should -Match 'linux-firmware'
        $script:Bootstrap | Should -Not -Match 'Remove-Item.*blacklist-radeon-instinct\.conf'
    }

    It 'pins the validated AMD and KWin device configuration' {
        $script:Bootstrap | Should -Match 'ATTRS\{vendor\}=="0x1002"'
        $script:Bootstrap | Should -Match 'ATTRS\{device\}=="0x7461"'
        $script:Bootstrap | Should -Match 'KWIN_RENDER_NODES=/dev/amd-v710-render'
        $script:Bootstrap | Should -Match 'KWIN_DRM_DEVICES=/dev/amd-v710-render:/dev/dri/by-path/platform-hermes-kms\.0-card'
        $script:Bootstrap | Should -Match 'initial_enabled=1'
        $script:Bootstrap | Should -Match '/usr/sbin/seatd'
        $script:Bootstrap | Should -Match 'hermes_kms_plasma_gpu_pairing = enabled'
    }

    It 'applies initial connector enablement after the Hermes setup helper' {
        $script:Bootstrap | Should -Match '(?s)hermes-kms-setup configure.*?options hermes_kms initial_enabled=1'
    }

    It 'forces an exclusive Hermes-KMS desktop' {
        $script:Bootstrap | Should -Match '"virtual-display": true'
        $script:Bootstrap | Should -Match '"force-virtual-display": true'
        $script:Bootstrap | Should -Match '"virtual-display-layout": "exclusive"'
    }

    It 'preserves the cloud user home when initializing a new home disk' {
        $script:Bootstrap | Should -Match '\$homeSeed'
        $script:Bootstrap | Should -Match 'sudo -n mount \$homeDevice \$homeSeed'
        $script:Bootstrap | Should -Match 'sudo -n cp -a "\$adminHome" "\$homeSeed/"'
        $script:Bootstrap | Should -Match '(?s)cp -a.*?umount.*?mount /home'
    }

    It 'merges the cloud SSH key into an existing home during reprovisioning' {
        $script:Bootstrap | Should -Match '\$cloudAuthorizedKeys'
        $script:Bootstrap | Should -Match 'authorized_keys'
        $script:Bootstrap | Should -Match 'Sort-Object -Unique'
        $script:Bootstrap | Should -Match '(?s)homeDevice.*?Sort-Object -Unique.*?hermesConfigDirectory'
    }

    It 'creates only disposable scratch after checking for an existing filesystem' {
        $script:Bootstrap | Should -Match '/mnt/scratch'
        $script:Bootstrap | Should -Match 'blkid'
        $script:Bootstrap | Should -Not -Match 'mkfs.*(/home|/dev/disk/azure/resource/part1)'
        $script:Bootstrap | Should -Not -Match 'flatpak|snap\s+install'
    }

    It 'submits a PIN with its request ID without exposing generated credentials' {
        $content = Get-RepoText 'scripts/bootstrap/Submit-HermesPin.ps1'
        $content | Should -Match '\$candidate = \$pending.requests | Select-Object -First 1'
        $content | Should -Match 'request_id = \$RequestId'
        $content | Should -Not -Match 'Write-Output \$password|ConvertTo-Json \$password'
    }

    It 'aborts bootstrap when a critical native command fails' {
        $script:Bootstrap | Should -Match 'Assert-NativeExit'
        $script:Bootstrap | Should -Match '\$LASTEXITCODE'
        $script:Bootstrap | Should -Match "Assert-NativeExit 'enable hermes'"
        $script:Bootstrap | Should -Match "Assert-NativeExit 'enable-linger'"
        $script:Bootstrap | Should -Match 'is-enabled hermes'
    }

    It 'formats disks only when blkid reports no filesystem and aborts on probe errors' {
        $script:Bootstrap | Should -Match '-notin 0, 2'
        $script:Bootstrap | Should -Match 'refusing to format'
    }

    It 'skips already-mounted filesystems using the mountpoint exit code' {
        $script:Bootstrap | Should -Match 'mountpoint -q /home'
        $script:Bootstrap | Should -Match 'mountpoint -q /mnt/scratch'
        $script:Bootstrap | Should -Not -Match 'if \(-not \(mountpoint'
    }

    It 'uses a supplied PIN without waiting on the pin file' {
        $content = Get-RepoText 'scripts/bootstrap/Submit-HermesPin.ps1'
        $content | Should -Match '(?s)if \(-not \$Pin\) \{.*?hermes-probe-pin\.txt'
    }

    It 'reports renderer, VAAPI, seat brokers, and listeners for acceptance' {
        $script:Status | Should -Match 'eglinfo'
        $script:Status | Should -Match 'vainfo'
        $script:Status | Should -Match 'hermes-kms-seatd@'
        $script:Status | Should -Match 'ss -ltn'
        $script:Status | Should -Match 'llvmpipe|softpipe|swrast'
        $script:Status | Should -Match 'throw'
    }
}
