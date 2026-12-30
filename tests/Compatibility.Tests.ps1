BeforeAll {
    $script:RepositoryRoot = Split-Path -Parent $PSScriptRoot
    . (Join-Path $RepositoryRoot 'src/common.ps1')
}

Describe 'Group contracts and worker results' {
    BeforeEach {
        Mock Write-AppLog {}
        Mock Start-Sleep {}
        Mock Start-ProjectScript { [pscustomobject]@{Id=123} }
        Mock Wait-ProjectProcesses {}
    }
    It 'starts only the maintenance API applications' {
        Invoke-AppGroup -Name maintenance
        Should -Invoke Start-ProjectScript -Times 2 -Exactly
        Should -Invoke Start-ProjectScript -Times 1 -ParameterFilter { $Name -eq 'start-futu-opend.ps1' }
        Should -Invoke Start-ProjectScript -Times 1 -ParameterFilter { $Name -eq 'start-ibgateway.ps1' }
        Should -Invoke Start-ProjectScript -Times 0 -ParameterFilter { $Name -eq 'start-obs.ps1' }
        Should -Invoke Wait-ProjectProcesses -Times 0
    }
    It 'uses TWS instead of IBKR Desktop and serializes US logins' {
        Invoke-AppGroup -Name us
        Should -Invoke Start-ProjectScript -Times 1 -ParameterFilter { $Name -eq 'start-tws.ps1' }
        Should -Invoke Start-ProjectScript -Times 1 -ParameterFilter { $Name -eq 'complete-us-login.ps1' }
        Should -Invoke Start-ProjectScript -Times 0 -ParameterFilter { $Name -eq 'start-ibkr-desktop.ps1' }
        Should -Invoke Start-ProjectScript -Times 0 -ParameterFilter { $Name -eq 'login-thinkorswim.ps1' }
    }
    It 'includes Futubull in CN and serializes CN logins' {
        Invoke-AppGroup -Name cn
        Should -Invoke Start-ProjectScript -Times 1 -ParameterFilter { $Name -eq 'start-futubull.ps1' }
        Should -Invoke Start-ProjectScript -Times 1 -ParameterFilter { $Name -eq 'complete-cn-login.ps1' }
        Should -Invoke Start-ProjectScript -Times 0 -ParameterFilter { $Name -eq 'login-zsqh-clients.ps1' }
        Should -Invoke Start-ProjectScript -Times 0 -ParameterFilter { $Name -eq 'login-futubull.ps1' }
    }
    It 'waits and aggregates workers only when requested' {
        Invoke-AppGroup -Name maintenance -Wait
        Should -Invoke Wait-ProjectProcesses -Times 1 -ParameterFilter { $Processes.Count -eq 2 }
    }
    It 'propagates a failed dispatch rather than logging success' {
        Mock Start-ProjectScript { throw 'synthetic dispatch failure' }
        { Invoke-AppGroup -Name maintenance } | Should -Throw '*dispatch failure*'
    }
}

Describe 'Process argument quoting and allowed entry points' {
    It 'quotes spaces and empty arguments' {
        ConvertTo-NativeArgument -Value 'a b' | Should -BeExactly '"a b"'
        ConvertTo-NativeArgument -Value '' | Should -BeExactly '""'
    }
    It 'doubles a trailing backslash before its closing quote' {
        ConvertTo-NativeArgument -Value 'C:\space dir\' | Should -BeExactly '"C:\space dir\\"'
    }
    It 'escapes a literal quote' {
        ConvertTo-NativeArgument -Value 'a"b' | Should -BeExactly '"a\"b"'
    }
    It 'rejects multiline and null arguments' {
        { ConvertTo-NativeArgument -Value "x`ny" } | Should -Throw
        { ConvertTo-NativeArgument -Value ("x" + [char]0) } | Should -Throw
    }
    It 'rejects unknown entry points without launching anything' {
        Mock Get-PowerShellExecutable { throw 'Unexpected launch request' }
        { Start-ProjectScript -Name '../secrets/anything.ps1' } | Should -Throw '*Unknown command*'
        Should -Invoke Get-PowerShellExecutable -Times 0
    }
    It 'rejects attempts to execute a dot-source helper as a command' {
        { Start-ProjectScript -Name 'common.ps1' } | Should -Throw '*Unknown command*'
    }
    Context 'Inert PowerShell workers' {
        BeforeEach {
            $ProjectRoot = Join-Path $TestDrive 'worker directory'
            $null = New-Item -Path (Join-Path $ProjectRoot 'config') -ItemType Directory -Force
            "@{ 'test worker.ps1' = 'scripts/test worker.ps1' }" |
                Set-Content -LiteralPath (Join-Path $ProjectRoot 'config/entrypoints.psd1')
            'param([int]$WorkerExit = 0); exit $WorkerExit' |
                Set-Content -LiteralPath (Join-Path $ProjectRoot 'test worker.ps1')
        }

        It 'starts a quoted noninteractive worker without a console and retains the exit code' {
            $worker = Start-ProjectScript -Name 'test worker.ps1' -ScriptArguments @('-WorkerExit', '7') -PassThru
            try {
                $worker.StartInfo.UseShellExecute | Should -BeFalse
                $worker.StartInfo.CreateNoWindow | Should -BeTrue
                $worker.StartInfo.WorkingDirectory | Should -BeExactly $ProjectRoot
                $worker.StartInfo.Arguments | Should -Match '"-NonInteractive".*"-File".*test worker\.ps1"'
                $worker.WaitForExit(15000) | Should -BeTrue
                $worker.Refresh()
                $worker.ExitCode | Should -Be 7
            } finally { $worker.Dispose() }
        }

        It 'omits an empty worker argument and observes successful exit' {
            $worker = Start-ProjectScript -Name 'test worker.ps1' -ScriptArguments $null -PassThru
            try {
                $worker.StartInfo.Arguments | Should -Not -Match '""\s*$'
                $worker.WaitForExit(15000) | Should -BeTrue
                $worker.Refresh()
                $worker.ExitCode | Should -Be 0
            } finally { $worker.Dispose() }
        }
    }
}

Describe 'Waiting for inert worker objects' {
    BeforeEach { Mock Get-Date { [datetime]'2026-01-01' } }
    It 'succeeds for workers that exit with zero' {
        $worker = [pscustomobject]@{Id=1;ExitCode=0}
        $worker | Add-Member ScriptMethod WaitForExit { param($milliseconds) return $true }
        $worker | Add-Member ScriptMethod Refresh {}
        { Wait-ProjectProcesses -Processes @($worker) } | Should -Not -Throw
    }
    It 'throws for nonzero worker exits' {
        $worker = [pscustomobject]@{Id=1;ExitCode=7}
        $worker | Add-Member ScriptMethod WaitForExit { param($milliseconds) return $true }
        $worker | Add-Member ScriptMethod Refresh {}
        { Wait-ProjectProcesses -Processes @($worker) } | Should -Throw '*workers failed*'
    }
    It 'throws without killing the app when the wait times out' {
        $worker = [pscustomobject]@{Id=1;ExitCode=$null}
        $worker | Add-Member ScriptMethod WaitForExit { param($milliseconds) return $false }
        Mock Stop-Process { throw 'Must not kill applications' }
        { Wait-ProjectProcesses -Processes @($worker) -TimeoutSeconds 1 } | Should -Throw '*deadline*' -ExceptionType ([TimeoutException])
        Should -Invoke Stop-Process -Times 0
    }
}

Describe 'Starter auto-login defaults' {
    BeforeEach {
        Mock Write-AppLog {}
        Mock Start-Sleep {}
        Mock Wait-ProjectProcesses {}
        Mock Start-ProjectScript { [pscustomobject]@{Id=1} }
    }
    It 'runs the configured login worker for an individual starter' {
        Invoke-AppLogin -Entry 'start-shinny.ps1'
        Should -Invoke Start-ProjectScript -Times 1 -ParameterFilter {
            $Name -eq 'login-zsqh-clients.ps1' -and ($ScriptArguments -join ' ') -eq '-Apps Q73N'
        }
    }
    It 'does nothing for a starter without a login definition' {
        Invoke-AppLogin -Entry 'start-wh6.ps1'
        Should -Invoke Start-ProjectScript -Times 0
    }
    It 'reports an empty suppression as an empty array, not null' {
        $suppression = Get-LoginSuppression -Entry 'start-excel.ps1' -GroupEntries @('start-excel.ps1')
        ($null -eq $suppression) | Should -BeFalse
        @($suppression).Count | Should -Be 0
    }
    It 'suppresses a starter login already covered by the group worker' {
        Invoke-AppGroup -Name cn
        Should -Invoke Start-ProjectScript -Times 1 -ParameterFilter {
            $Name -eq 'start-shinny.ps1' -and $ScriptArguments -contains '-NoLogin'
        }
        Should -Invoke Start-ProjectScript -Times 1 -ParameterFilter {
            $Name -eq 'start-yongchun.ps1' -and $ScriptArguments -contains '-NoLogin'
        }
        Should -Invoke Start-ProjectScript -Times 1 -ParameterFilter {
            $Name -eq 'start-futubull.ps1' -and $ScriptArguments -contains '-NoLogin'
        }
        Should -Invoke Start-ProjectScript -Times 1 -ParameterFilter { $Name -eq 'complete-cn-login.ps1' }
    }
    It 'keeps the starter login in a group without a covering worker' {
        Invoke-AppGroup -Name extra
        Should -Invoke Start-ProjectScript -Times 1 -ParameterFilter {
            $Name -eq 'start-futubull.ps1' -and $ScriptArguments -notcontains '-NoLogin'
        }
    }
}

Describe 'Yongchun launch gates with fake network boundaries' {
    BeforeAll {
        $script:YongchunStarter = Join-Path $RepositoryRoot 'scripts/apps/start-yongchun.ps1'
        # Find-NetRoute ships with Windows NetTCPIP; Mock needs an existing command.
        if (-not (Get-Command Find-NetRoute -ErrorAction SilentlyContinue)) {
            function global:Find-NetRoute { param($RemoteIPAddress) }
        }
    }
    BeforeEach {
        Mock Write-AppLog {}
        Mock Start-Sleep {}
        Mock Invoke-AppLogin { throw 'must not log in under -NoLogin' }
        Mock Get-Process { $null }
        Mock Start-ConfiguredApplication { $true }
        Mock Test-PortListening { throw 'proxy gate must not be probed' }
        Mock Find-NetRoute { throw 'route gate must not be probed' }
    }
    It 'requires TradingHost and RouteInterface together before launching' {
        { & $YongchunStarter -TradingHost '192.0.2.10' -NoLogin } | Should -Throw '*together*'
        { & $YongchunStarter -RouteInterface 'SyntheticVpn' -NoLogin } | Should -Throw '*together*'
        Should -Invoke Start-ConfiguredApplication -Times 0
    }
    It 'reuses a running client without probing any gate' {
        Mock Get-Process { [pscustomobject]@{ Id = 1 } }
        Mock Start-ConfiguredApplication { $false }
        & $YongchunStarter -ProxyPort 7890 -TradingHost '192.0.2.10' -RouteInterface 'SyntheticVpn' -NoLogin
        Should -Invoke Test-PortListening -Times 0
        Should -Invoke Find-NetRoute -Times 0
        Should -Invoke Start-ConfiguredApplication -Times 1
    }
    It 'launches once the proxy listens and every host routes through the interface' {
        Mock Test-PortListening { $true }
        Mock Find-NetRoute {
            [pscustomobject]@{ DestinationPrefix = '0.0.0.0/0'; InterfaceAlias = 'SyntheticVpn' }
        }
        & $YongchunStarter -ProxyPort 7890 -TradingHost '192.0.2.10', '192.0.2.11' -RouteInterface 'SyntheticVpn' -NoLogin
        Should -Invoke Find-NetRoute -Times 2 -Exactly
        Should -Invoke Test-PortListening -Times 1 -ParameterFilter { $Port -eq 7890 }
        Should -Invoke Start-ConfiguredApplication -Times 1 -ParameterFilter { $Name -eq 'yongchun' }
    }
    It 'fails closed without launching when the route uses another interface' {
        Mock Find-NetRoute {
            # Find-NetRoute also emits the source-address object, which has no prefix.
            [pscustomobject]@{ DestinationPrefix = '0.0.0.0/0'; InterfaceAlias = 'Ethernet' }
            [pscustomobject]@{ DestinationPrefix = $null; InterfaceAlias = 'SyntheticVpn' }
        }
        { & $YongchunStarter -TradingHost '192.0.2.10' -RouteInterface 'SyntheticVpn' -TimeoutSeconds 1 -NoLogin } |
            Should -Throw '*route to 192.0.2.10 on SyntheticVpn is unavailable*'
        Should -Invoke Start-ConfiguredApplication -Times 0
    }
    It 'fails closed without launching when the proxy never listens' {
        Mock Test-PortListening { $false }
        { & $YongchunStarter -ProxyPort 7890 -TimeoutSeconds 1 -NoLogin } | Should -Throw '*proxy on port 7890 is unavailable*'
        Should -Invoke Start-ConfiguredApplication -Times 0
    }
}

Describe 'Configured application launch reporting' {
    BeforeEach {
        Mock Write-AppLog {}
        Mock Get-LatestAppExecutable { 'C:\fake\Q73N.exe' }
    }
    It 'reports reuse without launching when the process exists' {
        Mock Get-Process { [pscustomobject]@{Id=1} }
        Mock Start-ManagedApplication { throw 'must not launch' }
        Start-ConfiguredApplication -Name 'shinny' -PassThru | Should -BeFalse
    }
    It 'reports a launch when no process exists' {
        Mock Get-Process { $null }
        Mock Start-ManagedApplication {}
        Start-ConfiguredApplication -Name 'shinny' -PassThru | Should -BeTrue
    }
}

Describe 'Compatibility entry points in an inert sandbox' {
    BeforeEach {
        # WSL may inherit PATHEXT=.CPL; native test-host invocation needs .EXE.
        $script:PreviousPathExt = $env:PATHEXT
        $env:PATHEXT = (@('.EXE') + @($env:PATHEXT -split ';') | Select-Object -Unique) -join ';'
        $script:Sandbox = Join-Path $TestDrive ([guid]::NewGuid().ToString() + ' with spaces')
        $script:Target = Join-Path $Sandbox 'scripts/apps'
        $null = New-Item -ItemType Directory -Path $Target -Force
        Copy-Item -LiteralPath (Join-Path $RepositoryRoot 'start-ibkr-desktop.ps1') -Destination $Sandbox
        $script:HostPath = (Get-Process -Id $PID).Path
    }
    AfterEach { $env:PATHEXT = $script:PreviousPathExt }
    It 'forwards named parameters and defaults without running the real implementation' {
        Set-Content -LiteralPath (Join-Path $Target 'start-ibkr-desktop.ps1') -Value 'param([string]$InstallDir = "C:\ntws", [int]$TimeoutSeconds = 60); "$InstallDir|$TimeoutSeconds"' -Encoding UTF8
        $result = & $HostPath -NoProfile -WindowStyle Hidden -File (Join-Path $Sandbox 'start-ibkr-desktop.ps1') -InstallDir 'synthetic path with spaces' -TimeoutSeconds 12
        $LASTEXITCODE | Should -Be 0
        $result | Should -BeExactly 'synthetic path with spaces|12'
    }
    It 'returns a nonzero exit for a failed implementation' {
        Set-Content -LiteralPath (Join-Path $Target 'start-ibkr-desktop.ps1') -Value 'param([string]$InstallDir, [int]$TimeoutSeconds); throw "synthetic failure"' -Encoding UTF8
        $previousPreference = $ErrorActionPreference
        try {
            $ErrorActionPreference = 'Continue'
            $null = & $HostPath -NoProfile -WindowStyle Hidden -File (Join-Path $Sandbox 'start-ibkr-desktop.ps1') 2>&1
            $exitCode = $LASTEXITCODE
        }
        finally { $ErrorActionPreference = $previousPreference }
        $exitCode | Should -Be 1
    }
    It 'passes on the exit code an implementation chose' {
        Set-Content -LiteralPath (Join-Path $Target 'start-ibkr-desktop.ps1') -Value 'param([string]$InstallDir, [int]$TimeoutSeconds); exit 2' -Encoding UTF8
        $null = & $HostPath -NoProfile -WindowStyle Hidden -File (Join-Path $Sandbox 'start-ibkr-desktop.ps1')
        $LASTEXITCODE | Should -Be 2
    }
}

Describe 'Sequential login coordinators' {
    BeforeAll {
        # Copy only the coordinator. Its relative common.ps1 loads inert stubs.
        $sandbox = Join-Path $TestDrive 'coordinators'
        $groups = Join-Path $sandbox 'scripts/groups'
        $null = New-Item -ItemType Directory -Path $groups, (Join-Path $sandbox 'src') -Force
        @'
function Start-ProjectScript {
    param($Name, $ScriptArguments, [switch]$PassThru)
    $calls.Add($Name)
    return [pscustomobject]@{ Id = 1 }
}
function Wait-ProjectProcesses {
    param($Processes, $TimeoutSeconds)
    if ($calls.Count -eq 1) { throw $firstFailure }
}
'@ | Set-Content -LiteralPath (Join-Path $sandbox 'src/common.ps1')
    }
    It 'stops <Market> on timeout but continues after a completed failure' -ForEach @(
        @{ Market = 'cn'; First = 'login-zsqh-clients.ps1'; Second = 'login-futubull.ps1' }
        @{ Market = 'us'; First = 'login-futubull.ps1'; Second = 'login-thinkorswim.ps1' }
    ) {
        $file = "complete-$Market-login.ps1"
        Copy-Item -LiteralPath (Join-Path $RepositoryRoot "scripts/groups/$file") -Destination $groups
        $coordinator = Join-Path $groups $file
        $calls = [Collections.Generic.List[string]]::new()
        $firstFailure = [TimeoutException]::new('fixture deadline')
        { & $coordinator } | Should -Throw '*fixture deadline*'
        $calls.Count | Should -Be 1
        $calls[0] | Should -Be $First

        $calls.Clear()
        $firstFailure = [Exception]::new('fixture exit failure')
        { & $coordinator } | Should -Throw "*$First*"
        ($calls -join ',') | Should -Be "$First,$Second"
    }
}
