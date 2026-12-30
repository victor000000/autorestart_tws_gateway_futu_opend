# Fake processes, ports and logs only; the real clients are never queried.
BeforeAll {
    $script:RepositoryRoot = Split-Path -Parent $PSScriptRoot
    . (Join-Path $RepositoryRoot 'src/common.ps1')
    . (Join-Path $RepositoryRoot 'src/status.ps1')
    $script:Start = [datetime]'2026-01-02 07:00:06'
    function New-StatusFolder {
        $path = Join-Path $TestDrive ([guid]::NewGuid().ToString())
        $null = New-Item -ItemType Directory -Path $path
        return $path
    }
    function Set-LogLines { param([string]$Folder, [string]$Name, [string[]]$Lines) [IO.File]::WriteAllLines((Join-Path $Folder $Name), $Lines) }
}

Describe 'Last Gateway login' {
    BeforeEach { $script:Folder = New-StatusFolder }
    It 'reports the newest login after the start, without any text from the line' {
        Set-LogLines $Folder 'launcher.log' @(
            '2026-01-02 07:00:13.282 INFO  [T] - ### onAuthenticationCompleted tokenProtocol=0; authenticated=true user=demo1234567'
            '2026-01-02 09:30:00.100 INFO  [T] - ### onAuthenticationCompleted tokenProtocol=0; authenticated=true user=demo1234567'
            '2026-01-02 09:30:01.000 INFO  [T] - something else')
        $result = Get-GatewayLogin -Since $Start -Directory $Folder
        $result.State | Should -Be 'in'
        $result.Text | Should -BeExactly 'last login completed 2026-01-02 09:30:00'
    }
    It 'reports a failed login that came last' {
        Set-LogLines $Folder 'launcher.log' @(
            '2026-01-02 07:00:13.282 INFO  [T] - ### onAuthenticationCompleted tokenProtocol=0; authenticated=true'
            '2026-01-02 08:00:00.000 INFO  [T] - ### onAuthenticationCompleted tokenProtocol=0; authenticated=false')
        (Get-GatewayLogin -Since $Start -Directory $Folder).State | Should -Be 'out'
    }
    It 'does not take a login of an earlier process' {
        Set-LogLines $Folder 'launcher.log' @('2026-01-01 07:00:13.282 INFO  [T] - ### onAuthenticationCompleted tokenProtocol=0; authenticated=true')
        (Get-GatewayLogin -Since $Start -Directory $Folder).State | Should -Be 'unknown'
    }
    It 'finds the login in the renamed file of the day before' {
        Set-LogLines $Folder 'launcher.log' @('2026-01-03 00:10:00.000 INFO  [T] - new day')
        Set-LogLines $Folder 'launcher.20260102.log' @('2026-01-02 07:00:13.282 INFO  [T] - ### onAuthenticationCompleted tokenProtocol=0; authenticated=true')
        (Get-GatewayLogin -Since $Start -Directory $Folder).State | Should -Be 'in'
    }
    It 'is not known without a start time' {
        Set-LogLines $Folder 'launcher.log' @('2026-01-02 07:00:13.282 INFO  [T] - ### onAuthenticationCompleted tokenProtocol=0; authenticated=true')
        (Get-GatewayLogin -Since $null -Directory $Folder).State | Should -Be 'unknown'
    }
    It 'is not known without a log' { (Get-GatewayLogin -Since $Start -Directory $Folder).State | Should -Be 'unknown' }
}

Describe 'Gateway connection to IBKR' {
    BeforeEach {
        $script:Settings = Join-Path (New-StatusFolder) 'jts.ini'
        [IO.File]::WriteAllLines($Settings, @('[Logon]', 'RemotePortOrderRouting=4001', 'UserNameToDirectory=synthetic'))
        $script:Connections = @()
        function New-FakeConnection {
            param([int]$RemotePort, [int]$LocalPort = 50000, [string]$Address = '192.0.2.1', [int]$Owner = 11, [string]$Time = '2026-01-02 13:15:43')
            [pscustomobject]@{ State = 'Established'; OwningProcess = $Owner; LocalPort = $LocalPort; RemotePort = $RemotePort; RemoteAddress = $Address; CreationTime = [datetime]$Time }
        }
    }
    It 'reports since when the session is connected' {
        $script:Connections = @((New-FakeConnection 4000 -Time '2026-01-02 07:00:20'), (New-FakeConnection 4001))
        $result = Get-GatewayConnection -ProcessIds 11 -Connections $Connections -SettingsPath $Settings
        $result.State | Should -Be 'in'
        $result.Text | Should -BeExactly 'connected to IBKR since 2026-01-02 13:15:43'
    }
    It 'reports a lost session although market data connections are open' {
        $script:Connections = @(New-FakeConnection 4000)
        (Get-GatewayConnection -ProcessIds 11 -Connections $Connections -SettingsPath $Settings).State | Should -Be 'out'
    }
    It 'does not count <What>' -ForEach @(
        @{ What = 'an API client on another computer'; Values = @{ RemotePort = 4001; LocalPort = 4001 } }
        @{ What = 'a local connection'; Values = @{ RemotePort = 4001; Address = '127.0.0.1' } }
        @{ What = 'the connection of another program'; Values = @{ RemotePort = 4001; Owner = 12 } }
    ) {
        $script:Connections = @(New-FakeConnection @Values)
        (Get-GatewayConnection -ProcessIds 11 -Connections $Connections -SettingsPath $Settings).State | Should -Be 'out'
    }
    It 'uses the server port from the Gateway settings' {
        [IO.File]::WriteAllLines($Settings, @('[Logon]', 'RemotePortOrderRouting=4000'))
        $script:Connections = @(New-FakeConnection 4000)
        (Get-GatewayConnection -ProcessIds 11 -Connections $Connections -SettingsPath $Settings).State | Should -Be 'in'
    }
}

Describe 'Last OpenD login' {
    BeforeEach { $script:Folder = New-StatusFolder }
    It 'reports market data <Quote> and trading <Trade> as <State>' -ForEach @(
        @{ Quote = 'true'; Trade = 'true'; State = 'in'; Text = 'logged in for market data, trading connection on (last change 2026-01-02 08:00:00)' }
        @{ Quote = 'true'; Trade = 'false'; State = 'in'; Text = 'logged in for market data, trading connection off (last change 2026-01-02 08:00:00)' }
        @{ Quote = 'false'; Trade = 'true'; State = 'out'; Text = 'not logged in for market data (last change 2026-01-02 08:00:00)' }
    ) {
        Set-LogLines $Folder 'FTGatewayGui_2026-01-02_07-00-06.log' @(
            '[2026-01-02 07:00:12] [DEBUG] Updated conn status in store. qotlogined: true trdlogined: true'
            "[2026-01-02 08:00:00] [DEBUG] Updated conn status in store. qotlogined: $Quote trdlogined: $Trade")
        $result = Get-OpenDLogin -Since $Start -Directory $Folder
        $result.State | Should -Be $State
        $result.Text | Should -BeExactly $Text
    }
    It 'looks past a newer file without a login, and ignores files named by user ID' {
        Set-LogLines $Folder 'FTGatewayGui_2026-01-02_07-00-06.log' @('[2026-01-02 07:00:12] [DEBUG] Updated conn status in store. qotlogined: true trdlogined: true')
        Set-LogLines $Folder 'FTGatewayGui_2026-01-02_09-00-00.log' @('[2026-01-02 09:00:00] [DEBUG] second start closed itself')
        Set-LogLines $Folder 'GTWLog_1234567_2026_01_02.log' @('[2026-01-02 10:00:00] [DEBUG] Updated conn status in store. qotlogined: false trdlogined: false')
        (Get-OpenDLogin -Since $Start -Directory $Folder).State | Should -Be 'in'
    }
    It 'reads a log that the client still has open for writing' {
        $path = Join-Path $Folder 'FTGatewayGui_2026-01-02_07-00-06.log'
        $writer = New-Object IO.StreamWriter((New-Object IO.FileStream($path, [IO.FileMode]::Create, [IO.FileAccess]::Write, [IO.FileShare]::ReadWrite)))
        try {
            $writer.WriteLine('[2026-01-02 07:00:12] [DEBUG] Updated conn status in store. qotlogined: true trdlogined: true')
            $writer.Flush()
            (Get-OpenDLogin -Since $Start -Directory $Folder).State | Should -Be 'in'
        }
        finally { $writer.Dispose() }
    }
    It 'reads only the end of a large log' {
        $path = Join-Path $Folder 'large.log'
        [IO.File]::WriteAllText($path, ('x' * 5000) + 'END')
        Get-LogTail -Path $path -MaxBytes 10 | Should -BeExactly 'xxxxxxxEND'
    }
}

Describe 'Data service state' {
    BeforeEach {
        $script:FakeInstance = [pscustomobject]@{ Ids = @(11); Since = $Start }
        $script:FakeLogin = [pscustomobject]@{ State = 'in'; Text = 'login text' }
        $script:FakeListeners = @([pscustomobject]@{ State = 'Listen'; LocalPort = 4001; OwningProcess = 11 })
        Mock Test-PortListening { $true }
        $script:Check = { Get-DataServiceStatus -Name 'Demo' -Port 4001 -Connections $FakeListeners -StartsAtSignIn $false -FindInstance { $FakeInstance } -FindEvidence { $FakeLogin } }
    }
    It 'is ok when it runs, owns its port and is logged in' {
        $result = & $Check
        $result.State | Should -Be 'ok'
        $result.Text | Should -BeExactly 'runs since 2026-01-02 07:00:06; port 4001 accepts connections; login text; does not start at sign-in'
    }
    It 'is missing when it does not run' {
        $FakeInstance = $null
        $FakeListeners = @()
        $result = & $Check
        $result.State | Should -Be 'missing'
        $result.Text | Should -BeExactly 'not running; does not start at sign-in'
        $result.Reason | Should -Be 'not-running'
    }
    It 'is missing when it runs but its port is closed, without trying to connect' {
        $FakeListeners = @()
        $result = & $Check
        Should -Invoke Test-PortListening -Times 0 -Exactly
        $result.State | Should -Be 'missing'
        $result.Reason | Should -Be 'port-closed'
    }
    It 'is missing when it is logged out' {
        $FakeLogin = @([pscustomobject]@{ State = 'out'; Text = 'out' }, [pscustomobject]@{ State = 'out'; Reason = 'session-lost'; Text = 'gone' })
        $result = & $Check
        $result.State | Should -Be 'missing'
        $result.Reason | Should -Be 'logged-out'
    }
    It 'is missing when it logged in but lost its connection' {
        $result = Get-DataServiceStatus -Name 'Demo' -Port 4001 -Connections $FakeListeners -FindInstance { $FakeInstance } -FindEvidence {
            $FakeLogin; [pscustomobject]@{ State = 'out'; Reason = 'session-lost'; Text = 'no connection' } }
        $result.State | Should -Be 'missing'
        $result.Reason | Should -Be 'session-lost'
        $result.Text | Should -Match 'login text; no connection; start at sign-in not known$'
    }
    It 'is not known when one of two pieces of evidence is not known' {
        (Get-DataServiceStatus -Name 'Demo' -Port 4001 -Connections $FakeListeners -FindInstance { $FakeInstance } -FindEvidence {
            $FakeLogin; [pscustomobject]@{ State = 'unknown'; Text = 'none' } }).State | Should -Be 'unknown'
    }
    It 'is not known without any evidence' {
        (Get-DataServiceStatus -Name 'Demo' -Port 4001 -Connections $FakeListeners -FindInstance { $FakeInstance } -FindEvidence { }).State | Should -Be 'unknown'
    }
    It 'is not known without a login record' {
        $FakeLogin = [pscustomobject]@{ State = 'unknown'; Text = 'none' }
        (& $Check).State | Should -Be 'unknown'
    }
    It 'is not known when another program answers on the port' {
        $FakeListeners = @([pscustomobject]@{ State = 'Listen'; LocalPort = 4001; OwningProcess = 12 })
        (& $Check).State | Should -Be 'unknown'
    }
    It 'is missing when its port is open but refuses the connection' {
        Mock Test-PortListening { $false }
        (& $Check).Reason | Should -Be 'port-closed'
    }
    It 'is not known when the network connections could not be read' {
        $FakeListeners = $null
        (& $Check).State | Should -Be 'unknown'
    }
    It 'is not known when a check fails, and does not repeat the error text' {
        $result = Get-DataServiceStatus -Name 'Demo' -Port 4001 -Connections $FakeListeners -FindInstance { throw 'private detail' } -FindEvidence { $FakeLogin }
        $result.State | Should -Be 'unknown'
        $result.Text | Should -Not -Match 'private'
    }
}

Describe 'CN and US programs' {
    It 'lists every program of both groups once and finds TWS under IBC' {
        Mock Get-Process { if ($Name -contains 'obs64') { [pscustomobject]@{ Id = 5; StartTime = $Start } } }
        Mock Get-IbcProcesses { [pscustomobject]@{ ProcessId = 6; CreationDate = $Start } }
        $result = @(Get-WorkspaceProgramStatus)
        $result.Name | Should -Be @('Excel', 'OBS', 'Q73N', 'AlgoMaster', 'wh6', 'Futubull', 'TWS', 'thinkorswim', 'TradingView')
        ($result[0].Groups + $result[2].Groups + $result[6].Groups) | Should -Be @('CN', 'US', 'CN', 'US')
        @($result | Where-Object State -eq 'runs').Name | Should -Be @('OBS', 'TWS')
        @($result | Where-Object State -eq 'off') | Should -HaveCount 7
    }
    It 'marks a program as not known when its check fails' {
        Mock Get-Process { }
        Mock Get-IbcProcesses { throw 'synthetic' }
        @(Get-WorkspaceProgramStatus | Where-Object State -eq 'unknown').Name | Should -Be 'TWS'
    }
}

Describe 'Sign-in tasks' {
    BeforeAll {
        function New-FakeTask {
            param([string]$Name, [string]$Command, [string]$State = 'Ready', [string]$Trigger = 'sign-in', [bool]$Enabled = $true, [string]$Root = $ProjectRoot)
            [pscustomobject]@{
                Name = $Name; Enabled = $State -ne 'Disabled'
                SignInTriggers = @(if ($Trigger -eq 'sign-in') { $Enabled })
                Arguments = "--headless `"powershell.exe`" -File `"$Root\$Command`" -TimeoutSeconds 900"
            }
        }
    }
    It 'lists only sign-in tasks of this project folder and whether they are on' {
        Mock Get-RootTask {
            New-FakeTask -Name 'on' -Command 'start-ibgateway.ps1'
            New-FakeTask -Name 'disabled' -Command 'start-yongchun.ps1' -State 'Disabled'
            New-FakeTask -Name 'trigger off' -Command 'start-tws.ps1' -Enabled $false
            New-FakeTask -Name 'daily' -Command 'start-tws.ps1' -Trigger 'daily'
            New-FakeTask -Name 'other project' -Command 'start-tws.ps1' -Root 'C:\synthetic'
        }
        $result = @(Get-SignInTask)
        $result.Name | Should -Be @('on', 'disabled', 'trigger off')
        $result.State | Should -Be @('on', 'off', 'off')
        $result[0].Command | Should -BeExactly 'start-ibgateway.ps1'
    }
    It 'says <Expected> for OpenD when the task for <Command> is <State>' -ForEach @(
        @{ Command = 'start-futu-opend.ps1'; State = 'on'; Expected = $true }
        @{ Command = 'start-futu-opend.ps1'; State = 'off'; Expected = $false }
        @{ Command = 'start-data-maintenance.ps1'; State = 'on'; Expected = $true }
        @{ Command = 'autostart-trading-apps.ps1'; State = 'on'; Expected = $true }
        @{ Command = 'start-ibgateway.ps1'; State = 'on'; Expected = $false }
    ) {
        Test-SignInStart -Starter 'start-futu-opend.ps1' -Tasks @([pscustomobject]@{ State = $State; Command = $Command }) | Should -Be $Expected
    }
    It 'says no when there is no task' { Test-SignInStart -Starter 'start-futu-opend.ps1' -Tasks @() | Should -BeFalse }
}

Describe 'JSON for other programs' {
    It 'keeps lists as lists, times with their offset, and unknown values as null' {
        $json = ConvertTo-StatusJson -Report ([pscustomobject]@{ Code = 2; Looks = 1; Tasks = @(); Services = @(
            [pscustomobject]@{ Name = 'Demo'; State = 'unknown'; Reason = $null; Port = 4001; Since = $null; StartsAtSignIn = $null; Text = 'text' }
        ); Programs = @([pscustomobject]@{ Name = 'Excel'; Groups = @('CN'); State = 'runs'; Since = $Start; Text = 'text' }) })
        # Compare text: PowerShell 7 would turn the time strings into dates.
        $flat = $json -replace '\s+', ''
        $flat | Should -Match '"code":2,"looks":1,"services":\[\{"name":"Demo","state":"unknown","reason":null,"port":4001,"since":null,"startsAtSignIn":null,"text":"text"\}\]'
        $flat | Should -Match '"programs":\[\{"name":"Excel","groups":\["CN"\],"state":"runs","since":"2026-01-02T07:00:06[+-]\d\d:\d\d"\}\]'
        $flat | Should -Match '"signInTasks":\[\]'
        ($json | ConvertFrom-Json).code | Should -Be 2
    }
}

Describe 'One complete look' {
    It 'asks for the network connections once and shares the answer' {
        Mock Get-ConnectionSnapshot { [pscustomobject]@{ State = 'Listen'; LocalPort = 4001; OwningProcess = 11 } }
        Mock Get-NetTCPConnection { throw 'A second query' }
        Mock Get-TradingWebsiteSetting {}
        Mock Get-SignInTask {}
        Mock Get-IbcProcesses {}
        Mock Get-RunningInstance {}
        Mock Test-PortListening { $true }
        $report = Get-StatusReport
        Should -Invoke Get-ConnectionSnapshot -Times 1 -Exactly
        $report.Services.State | Should -Be @('unknown', 'missing')
        $report.Code | Should -Be 1
    }
    It 'is not known, instead of missing, when that query fails' {
        Mock Get-ConnectionSnapshot { throw 'synthetic' }
        Mock Get-TradingWebsiteSetting {}
        Mock Get-SignInTask {}
        Mock Get-IbcProcesses {}
        Mock Get-RunningInstance {}
        $report = Get-StatusReport
        $report.Services.State | Should -Be @('unknown', 'unknown')
        $report.Code | Should -Be 2
    }
    It 'reports the website as <State> without changing the code' -ForEach @(
        @{ State = 'runs'; Setting = { [pscustomobject]@{ Folder = '/synthetic' } } }
        @{ State = 'off'; Setting = { [pscustomobject]@{ Folder = '/synthetic' } } }
        @{ State = 'unknown'; Setting = { throw 'synthetic' } }
    ) {
        Mock Get-TradingWebsiteSetting $Setting
        Mock New-TradingWebsiteRequest { [pscustomobject]@{} }
        Mock Get-TradingWebsiteStatus { [pscustomobject]@{ State = $State } }
        Mock Get-SignInTask {}
        Mock Get-ConnectionSnapshot {}
        Mock Get-DataServiceStatus { [pscustomobject]@{ State = 'ok' } }
        Mock Get-WorkspaceProgramStatus {}
        $report = Get-StatusReport
        $report.Website.State | Should -Be $State
        $report.Code | Should -Be 0
    }
}

Describe 'Trading website' {
    BeforeAll {
        function New-FakeRequest {
            param($Task)
            $client = [pscustomobject]@{} | Add-Member -MemberType ScriptMethod -Name Dispose -Value {} -PassThru
            [pscustomobject]@{ Url = 'http://127.0.0.1:1/'; Client = $client; Task = $Task; Clock = [Diagnostics.Stopwatch]::StartNew() }
        }
    }
    It 'says <State> when <Case>' -ForEach @(
        @{ Case = 'its own page answers'; Page = '<title>Trading desk</title>'; State = 'runs' }
        @{ Case = 'another page answers'; Page = '<title>Other</title>'; State = 'unknown' }
    ) {
        $result = Get-TradingWebsiteStatus -Request (New-FakeRequest ([Threading.Tasks.Task]::FromResult([string]$Page)))
        $result.State | Should -Be $State
        $result.Text | Should -Not -Match 'title'
    }
    It 'is off when nothing answers in time or the port refuses' {
        $open = New-Object 'Threading.Tasks.TaskCompletionSource[string]'
        (Get-TradingWebsiteStatus -Request (New-FakeRequest $open.Task) -LimitMilliseconds 50).State | Should -Be 'off'
        $refused = New-Object 'Threading.Tasks.TaskCompletionSource[string]'
        $refused.SetException((New-Object Net.WebException 'refused'))
        (Get-TradingWebsiteStatus -Request (New-FakeRequest $refused.Task)).State | Should -Be 'off'
    }
    It 'reads a real answer (<Status>) from a listener of this test' -ForEach @(
        @{ Status = '200 OK'; State = 'runs' }
        @{ Status = '500 Internal Server Error'; State = 'unknown' }
    ) {
        $listener = New-Object Net.Sockets.TcpListener ([Net.IPAddress]::Loopback, 0)
        $listener.Start()
        try {
            $request = New-TradingWebsiteRequest -Url "http://127.0.0.1:$($listener.LocalEndpoint.Port)/"
            $accepted = $listener.AcceptTcpClientAsync()
            $accepted.Wait(5000) | Should -BeTrue
            $stream = $accepted.Result.GetStream()
            $null = $stream.Read((New-Object byte[] 4096), 0, 4096)
            $body = '<title>Trading desk</title>'
            $answer = [Text.Encoding]::ASCII.GetBytes("HTTP/1.1 $Status`r`nContent-Length: $($body.Length)`r`nConnection: close`r`n`r`n$body")
            $stream.Write($answer, 0, $answer.Length)
            $accepted.Result.Close()
            (Get-TradingWebsiteStatus -Request $request -LimitMilliseconds 5000).State | Should -Be $State
        }
        finally { $listener.Stop() }
    }
    It 'reads the local file and refuses <Case>' -ForEach @(
        @{ Case = 'nothing'; Text = "Distribution = 'Ubuntu'; User = 'demo'; Folder = '/srv/demo desk'"; Problem = $null }
        @{ Case = 'a missing user'; Text = "Distribution = 'Ubuntu'; Folder = '/srv/demo'"; Problem = '*TradingWebsite.User*' }
        @{ Case = 'an option as a name'; Text = "Distribution = '--shutdown'; User = 'demo'; Folder = '/srv/demo'"; Problem = '*TradingWebsite.Distribution*' }
        @{ Case = 'a Windows folder'; Text = "Distribution = 'Ubuntu'; User = 'demo'; Folder = 'C:\demo'"; Problem = '*TradingWebsite.Folder*' }
    ) {
        $path = Join-Path (New-StatusFolder) 'local.psd1'
        Set-Content -LiteralPath $path -Value "@{ TradingWebsite = @{ $Text } }"
        if ($Problem) { { Get-TradingWebsiteSetting -Path $path } | Should -Throw $Problem }
        else { (Get-TradingWebsiteSetting -Path $path).Folder | Should -BeExactly '/srv/demo desk' }
    }
    It 'is not set up without the local file or its entry' {
        $folder = New-StatusFolder
        Get-TradingWebsiteSetting -Path (Join-Path $folder 'local.psd1') | Should -BeNullOrEmpty
        Set-Content -LiteralPath (Join-Path $folder 'local.psd1') -Value '@{}'
        Get-TradingWebsiteSetting -Path (Join-Path $folder 'local.psd1') | Should -BeNullOrEmpty
    }
}

Describe 'Second look' {
    BeforeEach {
        Mock Start-Sleep {}
        $script:LookCount = 0
        Mock Get-StatusReport {
            $reasons = $Rounds[$script:LookCount]
            $script:LookCount++
            $services = @($reasons | ForEach-Object { [pscustomobject]@{ State = $(if ($_) { 'missing' } else { 'ok' }); Reason = $_ } })
            [pscustomobject]@{ Code = (Get-StatusExitCode -Services $services); Looks = 1; Services = $services }
        }
    }
    It 'waits 30 seconds once and reports the recovered session' {
        $Rounds = @(@('session-lost', $null), @($null, $null))
        $report = Get-SettledStatusReport
        $report.Code | Should -Be 0
        $report.Looks | Should -Be 2
        Should -Invoke Start-Sleep -Times 1 -Exactly
        Should -Invoke Start-Sleep -Times 1 -Exactly -ParameterFilter { $Seconds -eq 30 }
    }
    It 'reports a session that stays lost, without a third look' {
        $Rounds = @(@('session-lost', $null), @('session-lost', $null))
        (Get-SettledStatusReport).Code | Should -Be 1
        $script:LookCount | Should -Be 2
    }
    It 'answers at once when <Case>' -ForEach @(
        @{ Case = 'all is ready'; First = @($null, $null); Code = 0 }
        @{ Case = 'OpenD is missing too'; First = @('session-lost', 'not-running'); Code = 1 }
        @{ Case = 'Gateway is logged out'; First = @('logged-out', $null); Code = 1 }
    ) {
        $Rounds = @(, $First)
        $report = Get-SettledStatusReport
        $report.Code | Should -Be $Code
        $report.Looks | Should -Be 1
        Should -Invoke Start-Sleep -Times 0 -Exactly
    }
}

Describe 'Exit code' {
    It 'returns <Code> for services <First>, <Second> and program <Program>' -ForEach @(
        @{ First = 'ok'; Second = 'ok'; Program = 'off'; Code = 0 }
        @{ First = 'ok'; Second = 'missing'; Program = 'runs'; Code = 1 }
        @{ First = 'unknown'; Second = 'missing'; Program = 'runs'; Code = 1 }
        @{ First = 'ok'; Second = 'unknown'; Program = 'runs'; Code = 2 }
        @{ First = 'ok'; Second = 'ok'; Program = 'unknown'; Code = 2 }
    ) {
        Get-StatusExitCode -Services @([pscustomobject]@{ State = $First }, [pscustomobject]@{ State = $Second }) `
            -Programs @([pscustomobject]@{ State = $Program }) | Should -Be $Code
    }
}

Describe 'The command only looks' {
    It 'calls nothing that starts, stops, logs in, shows a window or writes' {
        foreach ($file in 'src/status.ps1', 'scripts/operations/show-status.ps1') {
            $tokens = $null; $errors = $null
            $ast = [Management.Automation.Language.Parser]::ParseFile((Join-Path $RepositoryRoot $file), [ref]$tokens, [ref]$errors)
            $calls = @($ast.FindAll({ param($node) $node -is [Management.Automation.Language.CommandAst] }, $true) | ForEach-Object { $_.GetCommandName() } | Where-Object { $_ })
            $calls | Should -Not -BeNullOrEmpty
            # Waiting is the one Start- command that starts nothing.
            $calls | Where-Object { $_ -ne 'Start-Sleep' -and $_ -match '^(Start|Stop|Invoke|Set|Add|Remove|Out|Write|Send|Show|Hide|Restart)-' } | Should -BeNullOrEmpty
        }
    }
}
