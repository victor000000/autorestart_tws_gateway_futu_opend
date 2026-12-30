# Real Windows PowerShell 5.1 children with the module path a PowerShell 7 shell hands on.
# They run a sandbox copy whose launcher and process checks are stubs.
BeforeDiscovery {
    $installed = Join-Path $env:ProgramFiles 'PowerShell/7/Modules'
    $pathCases = @(@{ Kind = 'synthetic'; Installed = $null })
    if (Test-Path -LiteralPath (Join-Path $installed 'Microsoft.PowerShell.Utility')) {
        $pathCases += @{ Kind = 'installed'; Installed = $installed }
    }
}

BeforeAll {
    $script:RepositoryRoot = Split-Path -Parent $PSScriptRoot
    $script:WindowsPowerShell = Join-Path $env:SystemRoot 'System32/WindowsPowerShell/v1.0/powershell.exe'

    # Like the PowerShell 7 module: exports the command, but 5.1 may not load it.
    $script:NewerModules = Join-Path $TestDrive 'newer modules'
    $utility = Join-Path $NewerModules 'Microsoft.PowerShell.Utility'
    $null = New-Item -ItemType Directory -Path $utility
    Set-Content -LiteralPath (Join-Path $utility 'Microsoft.PowerShell.Utility.psd1') -Encoding UTF8 -Value (
        "@{ ModuleVersion = '7.0.0.0'; GUID = '1da87e53-152b-403e-98dc-74d7b4d63d59'; PowerShellVersion = '7.0'; " +
        "CompatiblePSEditions = @('Core'); CmdletsToExport = @('Import-PowerShellDataFile') }")

    function Invoke-InheritedChild {
        param([string]$Modules, [string]$Arguments, [string]$Directory = $TestDrive)
        $info = New-Object Diagnostics.ProcessStartInfo($WindowsPowerShell, "-NoProfile -NonInteractive -ExecutionPolicy Bypass $Arguments")
        $info.WorkingDirectory = $Directory
        $info.UseShellExecute = $false
        $info.CreateNoWindow = $true
        $info.RedirectStandardOutput = $true
        $info.RedirectStandardError = $true
        $info.EnvironmentVariables['PSModulePath'] = @(
            $Modules, (Join-Path $env:ProgramFiles 'WindowsPowerShell\Modules'),
            (Join-Path $env:SystemRoot 'system32\WindowsPowerShell\v1.0\Modules')) -join ';'
        $process = [Diagnostics.Process]::Start($info)
        try {
            $errorText = $process.StandardError.ReadToEndAsync()
            $output = $process.StandardOutput.ReadToEnd()
            if (-not $process.WaitForExit(60000)) { $process.Kill(); throw 'The child did not finish.' }
            return [pscustomobject]@{ ExitCode = $process.ExitCode; Output = $output; Error = $errorText.Result }
        }
        finally { $process.Dispose() }
    }

    function New-CommandSandbox {
        $sandbox = Join-Path $TestDrive ([guid]::NewGuid().ToString() + ' with spaces')
        $null = New-Item -ItemType Directory -Path $sandbox
        foreach ($folder in 'src', 'config', 'scripts') {
            Copy-Item -LiteralPath (Join-Path $RepositoryRoot $folder) -Destination $sandbox -Recurse
        }
        foreach ($command in 'show-status.ps1', 'start-data-maintenance.ps1') {
            Copy-Item -LiteralPath (Join-Path $RepositoryRoot $command) -Destination $sandbox
        }
        # The last definition wins, so nothing real is queried or launched.
        Add-Content -LiteralPath (Join-Path $sandbox 'src/common.ps1') -Encoding UTF8 -Value @"

function Start-ProjectScript { param(`$Name, `$ScriptArguments, [switch]`$PassThru) "STUB launch `$Name" | Out-Host }
"@
        Add-Content -LiteralPath (Join-Path $sandbox 'src/status.ps1') -Encoding UTF8 -Value @"

function Get-RunningInstance { param(`$Name) [pscustomobject]@{ Ids = @(1); Since = [datetime]'2026-01-02 07:00:06' } }
function Get-SignInTask { [pscustomobject]@{ Name = 'Synthetic'; State = 'on'; Command = 'start-ibgateway.ps1'; Text = 'synthetic task' } }
function Get-IbcProcesses { param(`$Application) }
function Get-TradingWebsiteSetting {}
function Get-ConnectionSnapshot { foreach (`$port in 4001, 11111) { [pscustomobject]@{ State = 'Listen'; LocalPort = `$port; OwningProcess = 1 } } }
function Test-PortListening { param(`$Port) `$true }
function Get-GatewayLogin { param(`$Since) [pscustomobject]@{ State = 'in'; Text = 'synthetic login' } }
function Get-GatewayConnection { param(`$ProcessIds, `$Connections) [pscustomobject]@{ State = 'in'; Text = 'synthetic connection' } }
function Get-OpenDLogin { param(`$Since) [pscustomobject]@{ State = 'in'; Text = 'synthetic login' } }
"@
        return $sandbox
    }
}

Describe 'Windows PowerShell 5.1 with a <Kind> PowerShell 7 module path' -ForEach $pathCases {
    BeforeAll { $script:Modules = if ($Installed) { $Installed } else { $NewerModules } }
    It 'loses a command of its own without the repair' {
        (Invoke-InheritedChild -Modules $Modules -Arguments '-Command "$null = Get-Command Import-PowerShellDataFile -ErrorAction Stop"').ExitCode | Should -Not -Be 0
    }
    It 'runs show-status completely' {
        $sandbox = New-CommandSandbox
        $result = Invoke-InheritedChild -Modules $Modules -Directory $sandbox -Arguments '-File .\show-status.ps1'
        $result.Error | Should -BeNullOrEmpty
        $result.ExitCode | Should -Be 0
        @($result.Output -split '\r?\n' | Where-Object { $_ }) | Should -HaveCount 12
    }
    It 'prints only JSON with -Json' {
        $sandbox = New-CommandSandbox
        $result = Invoke-InheritedChild -Modules $Modules -Directory $sandbox -Arguments '-File .\show-status.ps1 -Json -SecondLook'
        $result.ExitCode | Should -Be 0
        $status = $result.Output | ConvertFrom-Json
        $status.looks | Should -Be 1
        $status.services.state | Should -Be @('ok', 'ok')
        $status.services.startsAtSignIn | Should -Be @($true, $false)
        $status.programs | Should -HaveCount 9
        $status.signInTasks.name | Should -Be 'Synthetic'
    }
    It 'dispatches the maintenance group' {
        $sandbox = New-CommandSandbox
        $result = Invoke-InheritedChild -Modules $Modules -Directory $sandbox -Arguments '-File .\start-data-maintenance.ps1'
        $result.Error | Should -BeNullOrEmpty
        $result.ExitCode | Should -Be 0
        $result.Output | Should -Match 'STUB launch start-futu-opend\.ps1'
        $result.Output | Should -Match 'STUB launch start-ibgateway\.ps1'
    }
}

Describe 'Module folders after the repair' {
    It 'keeps every other folder in order and changes nothing the second time' {
        $script = Join-Path $RepositoryRoot 'src/powershell-host.ps1'
        $command = "-Command `". '$script'; `$first = `$env:PSModulePath; . '$script'; if (`$first -cne `$env:PSModulePath) { exit 9 }; `$first`""
        $result = Invoke-InheritedChild -Modules 'C:\synthetic one;C:\synthetic two' -Arguments $command
        $result.ExitCode | Should -Be 0
        $folders = $result.Output.Trim() -split ';'
        $folders[0] | Should -Be (Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\Modules')
        $folders[1..3] | Should -Be @('C:\synthetic one', 'C:\synthetic two', (Join-Path $env:ProgramFiles 'WindowsPowerShell\Modules'))
        $folders | Should -HaveCount 4
    }
}

Describe 'show-status when it breaks off' {
    BeforeEach { $script:Sandbox = New-CommandSandbox }
    It 'ends with 2, not known, when <Reason>' -ForEach @(
        @{ Reason = 'the shared helpers fail to load'; Break = { Set-Content -LiteralPath (Join-Path $Sandbox 'src/common.ps1') -Value 'throw "synthetic"' } }
        @{ Reason = 'the group list is missing'; Break = { Remove-Item -LiteralPath (Join-Path $Sandbox 'config/groups.psd1') } }
        @{ Reason = 'its implementation is missing'; Break = { Remove-Item -LiteralPath (Join-Path $Sandbox 'scripts/operations/show-status.ps1') } }
    ) {
        & $Break
        (Invoke-InheritedChild -Modules $NewerModules -Directory $Sandbox -Arguments '-File .\show-status.ps1').ExitCode | Should -Be 2
    }
    It 'ends with 2 for a parameter it does not know' {
        (Invoke-InheritedChild -Modules $NewerModules -Directory $Sandbox -Arguments '-File .\show-status.ps1 -Unknown').ExitCode | Should -Be 2
    }
}
