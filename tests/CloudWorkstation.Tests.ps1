Describe 'AzCloudWs lifecycle' {
    BeforeAll {
        $modulePath = Join-Path $PSScriptRoot '../src/AzCloudWs/AzCloudWs.psd1'
        Import-Module $modulePath -Force
    }

    It 'deallocates without deleting disks' {
        Mock Invoke-AzCli -ModuleName AzCloudWs { return '{"status":200}' }
        Stop-CloudWorkstation
        Assert-MockCalled Invoke-AzCli -ModuleName AzCloudWs -Times 1 -Exactly -ParameterFilter {
            $Arguments -contains 'power-state' -and $Arguments -contains 'deallocate'
        }
        Assert-MockCalled Invoke-AzCli -ModuleName AzCloudWs -Times 0 -ParameterFilter {
            $Arguments -contains 'delete' -or $Arguments -contains 'destroy'
        }
    }

    It 'starts the existing workstation' {
        Mock Invoke-AzCli -ModuleName AzCloudWs { return '{"status":200}' }
        Start-CloudWorkstation
        Assert-MockCalled Invoke-AzCli -ModuleName AzCloudWs -Times 1 -Exactly -ParameterFilter {
            $Arguments -contains 'power-state' -and $Arguments -contains 'start'
        }
    }

    It 'returns status and disk metadata' {
        Mock Invoke-AzCli -ModuleName AzCloudWs {
            return '{"status":200,"results":{"Vm":{"name":"wsprod-vm"},"InstanceView":{"powerState":"deallocated"}}}'
        }
        Mock Invoke-TerraformCli -ModuleName AzCloudWs {
            return '{"public_ip_address":{"value":"20.120.15.68"},"home_disk_id":{"value":"/subscriptions/disks/wsprod-home"}}'
        }
        $status = Get-CloudWorkstation
        $status.Name | Should -Be 'wsprod-vm'
        $status.PowerState | Should -Be 'deallocated'
        $status.PublicIpAddress | Should -Be '20.120.15.68'
        $status.HomeDiskId | Should -Be '/subscriptions/disks/wsprod-home'
    }

    It 'opens only the requested Hermes tunnel' {
        Mock Start-Process -ModuleName AzCloudWs {
            param($ArgumentList)
            $script:CapturedSshArguments = $ArgumentList
            return [pscustomobject]@{ Id = 1234 }
        }
        Connect-CloudWorkstation -PublicIpAddress 20.120.15.68 -Tunnel
        $script:CapturedSshArguments | Should -Match '-N'
        $script:CapturedSshArguments | Should -Match '127\.0\.0\.1:47990:127\.0\.0\.1:47990'
    }

    It 'aborts reset when the saved plan deletes the home disk' {
        Mock Invoke-TerraformCli -ModuleName AzCloudWs {
            if ($Arguments[0] -eq 'show') {
                return '{"resource_changes":[{"address":"azurerm_managed_disk.home","change":{"actions":["delete"]}}]}'
            }
            return '{}'
        }
        { Reset-CloudWorkstation -PlanPath /tmp/ws.tfplan } | Should -Throw '*home disk deletion*'
        Assert-MockCalled Invoke-TerraformCli -ModuleName AzCloudWs -Times 0 -ParameterFilter {
            $Arguments[0] -eq 'apply'
        }
    }

    It 'applies a saved plan with no home disk deletion' {
        Mock Invoke-TerraformCli -ModuleName AzCloudWs {
            if ($Arguments[0] -eq 'show') {
                return '{"resource_changes":[{"address":"azurerm_linux_virtual_machine.ws","change":{"actions":["create"]}}]}'
            }
            return '{}'
        }
        Reset-CloudWorkstation -PlanPath /tmp/ws.tfplan
        Assert-MockCalled Invoke-TerraformCli -ModuleName AzCloudWs -Times 1 -Exactly -ParameterFilter {
            $Arguments[0] -eq 'plan' -and $Arguments -contains '-replace=azurerm_linux_virtual_machine.ws'
        }
        Assert-MockCalled Invoke-TerraformCli -ModuleName AzCloudWs -Times 1 -Exactly -ParameterFilter {
            $Arguments[0] -eq 'apply' -and $Arguments -contains '/tmp/ws.tfplan'
        }
    }

    It 'updates access with a scoped saved plan for the current public IP /32' {
        Mock Invoke-RestMethod -ModuleName AzCloudWs { return '203.0.113.10' }
        Mock Invoke-TerraformCli -ModuleName AzCloudWs { return '{}' }
        Update-CloudWorkstationAccess
        Assert-MockCalled Invoke-TerraformCli -ModuleName AzCloudWs -Times 1 -Exactly -ParameterFilter {
            $Arguments[0] -eq 'plan' -and
            $Arguments -contains '-target=azurerm_network_security_group.ws' -and
            ($Arguments -join ' ') -match '203\.0\.113\.10/32'
        }
        Assert-MockCalled Invoke-TerraformCli -ModuleName AzCloudWs -Times 1 -Exactly -ParameterFilter {
            $Arguments[0] -eq 'apply' -and $Arguments -notcontains '-auto-approve'
        }
    }

    It 'aborts access update when the scoped plan deletes the home disk' {
        Mock Invoke-RestMethod -ModuleName AzCloudWs { return '203.0.113.10' }
        Mock Invoke-TerraformCli -ModuleName AzCloudWs {
            if ($Arguments[0] -eq 'show') {
                return '{"resource_changes":[{"address":"azurerm_managed_disk.home","change":{"actions":["delete"]}}]}'
            }
            return '{}'
        }
        { Update-CloudWorkstationAccess } | Should -Throw '*home disk deletion*'
        Assert-MockCalled Invoke-TerraformCli -ModuleName AzCloudWs -Times 0 -ParameterFilter {
            $Arguments[0] -eq 'apply'
        }
    }

    It 'runs the guest acceptance probe over SSH' {
        Mock Invoke-SshCommand -ModuleName AzCloudWs { return 'AMD Radeon Pro V710 MxGPU' }
        $result = Invoke-CloudWorkstationProbe -PublicIpAddress 20.120.15.68
        $result | Should -Match 'AMD Radeon Pro V710'
        Assert-MockCalled Invoke-SshCommand -ModuleName AzCloudWs -Times 1 -Exactly -ParameterFilter {
            $Command -match 'Get-CloudWorkstationStatus\.ps1'
        }
    }

    It 'maps every public verb to exactly one lifecycle function' {
        $scriptPath = Join-Path $PSScriptRoot '../scripts/ws.ps1'
        $cases = @(
            @{ Verb = 'up'; Function = 'Start-CloudWorkstation' },
            @{ Verb = 'down'; Function = 'Stop-CloudWorkstation' },
            @{ Verb = 'status'; Function = 'Get-CloudWorkstation' },
            @{ Verb = 'reprovision'; Function = 'Reset-CloudWorkstation' },
            @{ Verb = 'connect'; Function = 'Connect-CloudWorkstation' },
            @{ Verb = 'update-access'; Function = 'Update-CloudWorkstationAccess' },
            @{ Verb = 'probe'; Function = 'Invoke-CloudWorkstationProbe' }
        )
        foreach ($case in $cases) {
            Mock -CommandName $case.Function { return $null }
            & $scriptPath $case.Verb -PublicIpAddress 20.120.15.68
            Assert-MockCalled -CommandName $case.Function -Times 1 -Exactly
        }
    }

    It 'rejects unknown verbs before Azure is called' {
        Mock Invoke-AzCli -ModuleName AzCloudWs { return '{}' }
        $scriptPath = Join-Path $PSScriptRoot '../scripts/ws.ps1'
        { & $scriptPath invalid-action } | Should -Throw
        Assert-MockCalled Invoke-AzCli -ModuleName AzCloudWs -Times 0
    }

    It 'applies the approved home disk performance through ARM' {
        Mock Get-AzureAccessToken -ModuleName AzCloudWs { return 'token' }
        Mock Invoke-RestMethod -ModuleName AzCloudWs {
            $script:CapturedDiskPatch = @{
                Uri = $Uri
                Method = $Method
                Body = $Body
            }
            return [pscustomobject]@{ id = '/subscriptions/disks/wsprod-home' }
        }
        $env:AZURE_SUBSCRIPTION_ID = '16b01b89-c64e-4261-8a5c-42b5e6786cc8'
        Set-CloudWorkstationDiskPerformance -DiskName wsprod-home
        $script:CapturedDiskPatch.Uri | Should -Match 'resourceGroups/rg-wsprod/providers/Microsoft.Compute/disks/wsprod-home'
        $script:CapturedDiskPatch.Method | Should -Be 'Patch'
        $script:CapturedDiskPatch.Body | Should -Match '"diskIOPSReadWrite":\s*22800'
        $script:CapturedDiskPatch.Body | Should -Match '"diskMBpsReadWrite":\s*540'
    }

    It 'requires Terraform, coverage, and diff checks in the validation gate' {
        $validationPath = Join-Path $PSScriptRoot '../scripts/validation.ps1'
        $content = if (Test-Path $validationPath) { Get-Content -Raw $validationPath } else { '' }
        $content | Should -Match 'terraform'
        $content | Should -Match 'Invoke-Pester'
        $content | Should -Match 'CodeCoverage'
        $content | Should -Match 'CoveragePercent'
        $content | Should -Match '85'
        $content | Should -Match 'git diff --check'
    }
}
