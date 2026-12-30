# Read-only status checks. Nothing here starts, stops, logs in, or writes a log.
# Only times and yes/no login states are taken from vendor logs, never the lines
# themselves: those can hold account details.

function Get-RunningInstance {
    # Earliest instance of the named processes, or $null when none runs.
    param([Parameter(Mandatory = $true)][string[]]$Name)
    $found = @(Get-Process -Name $Name -ErrorAction SilentlyContinue)
    if ($found.Count -eq 0) { return $null }
    # Windows can refuse the start time of another user's or an elevated process.
    $starts = @(foreach ($process in $found) { try { $process.StartTime } catch { $null } }) |
        Where-Object { $_ } | Sort-Object
    return [pscustomobject]@{
        Ids = @($found | ForEach-Object { [int]$_.Id })
        Since = $starts | Select-Object -First 1
    }
}

function Join-RunningInstance {
    # IBC hosts TWS and Gateway in Java, so those come from Win32_Process instead.
    param($Direct, [AllowEmptyCollection()][object[]]$Hosted = @())
    $ids = @($Hosted | ForEach-Object { [int]$_.ProcessId })
    $starts = @($Hosted | ForEach-Object { $_.CreationDate })
    if ($Direct) { $ids += $Direct.Ids; $starts += $Direct.Since }
    if ($ids.Count -eq 0) { return $null }
    return [pscustomobject]@{ Ids = $ids; Since = $starts | Where-Object { $_ } | Sort-Object | Select-Object -First 1 }
}

function Get-LogTail {
    # The running client keeps its log open for writing, so share every access.
    # The size limit keeps the command quick when a log has grown large.
    param([Parameter(Mandatory = $true)][string]$Path, [int]$MaxBytes = 4MB)
    $stream = New-Object IO.FileStream($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, ([IO.FileShare]'ReadWrite, Delete'))
    try {
        if ($stream.Length -gt $MaxBytes) { $null = $stream.Seek(-$MaxBytes, [IO.SeekOrigin]::End) }
        $reader = New-Object IO.StreamReader($stream, [Text.Encoding]::UTF8)
        return $reader.ReadToEnd()
    }
    finally { $stream.Dispose() }
}

function Get-LastLogMatch {
    # Last match at or after Since, looking at the newest files first.
    param(
        [AllowEmptyCollection()][string[]]$Path = @(),
        [Parameter(Mandatory = $true)][string]$Pattern,
        [AllowNull()][Nullable[datetime]]$Since
    )
    # Without a start time a login cannot be told from one of an earlier process.
    if ($null -eq $Since) { return $null }
    foreach ($file in $Path) {
        $match = [regex]::Match((Get-LogTail -Path $file), $Pattern, [Text.RegularExpressions.RegexOptions]'Multiline, RightToLeft')
        if (-not $match.Success) { continue }
        $time = [datetime]::MinValue
        $parsed = [datetime]::TryParseExact($match.Groups['time'].Value, 'yyyy-MM-dd HH:mm:ss',
            [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::None, [ref]$time)
        # Log times have whole seconds; the process start time does not.
        if ($parsed -and $time -ge $Since.AddSeconds(-1)) {
            return [pscustomobject]@{ Time = $time; Match = $match }
        }
    }
    return $null
}

function Get-GatewayLogin {
    param([AllowNull()][Nullable[datetime]]$Since, [string]$Directory = $IbGatewayDir)
    # Gateway renames launcher.log to launcher.<date>.log on a new day.
    $files = @(Join-Path $Directory 'launcher.log' | Where-Object { Test-Path -LiteralPath $_ -PathType Leaf })
    $files += @(Get-ChildItem -LiteralPath $Directory -Filter 'launcher.2*.log' -File -ErrorAction SilentlyContinue |
        Sort-Object Name -Descending | Select-Object -First 2 | ForEach-Object { $_.FullName })
    $pattern = '^(?<time>\d{4}-\d\d-\d\d \d\d:\d\d:\d\d)\.\d+ .*onAuthenticationCompleted .*authenticated=(?<ok>true|false)'
    $last = Get-LastLogMatch -Path $files -Pattern $pattern -Since $Since
    if (-not $last) { return [pscustomobject]@{ State = 'unknown'; Text = 'no login found in its log since the start' } }
    $when = $last.Time.ToString('yyyy-MM-dd HH:mm:ss')
    if ($last.Match.Groups['ok'].Value -eq 'true') { return [pscustomobject]@{ State = 'in'; Text = "last login completed $when" } }
    return [pscustomobject]@{ State = 'out'; Text = "last login failed $when" }
}

function Get-OpenDLogin {
    param(
        [AllowNull()][Nullable[datetime]]$Since,
        [string]$Directory = (Join-Path $env:APPDATA 'com.futunn.FutuOpenD\Log')
    )
    # One file per start, named by start time. Other files there carry the user ID in their name.
    $files = @(Get-ChildItem -LiteralPath $Directory -Filter 'FTGatewayGui_*.log' -File -ErrorAction SilentlyContinue |
        Sort-Object Name -Descending | Select-Object -First 5 | ForEach-Object { $_.FullName })
    $pattern = '^\[(?<time>\d{4}-\d\d-\d\d \d\d:\d\d:\d\d)\] .*qotlogined: (?<quote>true|false) trdlogined: (?<trade>true|false)'
    $last = Get-LastLogMatch -Path $files -Pattern $pattern -Since $Since
    if (-not $last) { return [pscustomobject]@{ State = 'unknown'; Text = 'no login found in its log since the start' } }
    $when = $last.Time.ToString('yyyy-MM-dd HH:mm:ss')
    $trade = if ($last.Match.Groups['trade'].Value -eq 'true') { 'on' } else { 'off' }
    # Market data is the service here; the trading connection is only reported.
    if ($last.Match.Groups['quote'].Value -eq 'true') {
        return [pscustomobject]@{ State = 'in'; Text = "logged in for market data, trading connection $trade (last change $when)" }
    }
    return [pscustomobject]@{ State = 'out'; Text = "not logged in for market data (last change $when)" }
}

function Get-ConnectionSnapshot {
    # One query costs about a second whatever it asks for, so all checks share it.
    return @(Get-NetTCPConnection -State Listen, Established -ErrorAction Stop)
}

function Get-GatewayConnection {
    # A login can be hours old, so look at the session itself: the connection from
    # Gateway to the IBKR server port in its settings. Market data uses other
    # connections, which stay open when this one is lost.
    param(
        [Parameter(Mandatory = $true)][int[]]$ProcessIds,
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][object[]]$Connections,
        [int]$ApiPort = 4001,
        [string]$SettingsPath = (Join-Path $IbGatewayDir 'jts.ini')
    )
    $serverPort = 4001
    if ((Test-Path -LiteralPath $SettingsPath -PathType Leaf) -and
        (Get-LogTail -Path $SettingsPath) -match '(?m)^RemotePortOrderRouting=(\d{1,5})\r?$') { $serverPort = [int]$Matches[1] }
    # An API client on another computer is also an outside connection, but on the local API port.
    $outside = @($Connections | Where-Object {
            $_.State -eq 'Established' -and $ProcessIds -contains [int]$_.OwningProcess -and $_.LocalPort -ne $ApiPort -and
            $_.RemoteAddress -notmatch '^(127\.|::1$|::ffff:127\.)' })
    $session = @($outside | Where-Object { $_.RemotePort -eq $serverPort } | Sort-Object CreationTime -Descending)
    if ($session.Count) {
        return [pscustomobject]@{ State = 'in'; Reason = 'session-lost'; Text = 'connected to IBKR since ' + $session[0].CreationTime.ToString('yyyy-MM-dd HH:mm:ss') }
    }
    return [pscustomobject]@{ State = 'out'; Reason = 'session-lost'; Text = 'no connection to the IBKR server now' }
}

function Get-DataServiceStatus {
    # ok: runs, answers on its port, and all evidence says it is logged in.
    # missing: it cannot serve data now. unknown: the evidence is incomplete.
    param(
        [Parameter(Mandatory = $true)][string]$Name,
        [Parameter(Mandatory = $true)][int]$Port,
        # From Get-ConnectionSnapshot; $null when that failed.
        [Parameter(Mandatory = $true)][AllowNull()][AllowEmptyCollection()][object[]]$Connections,
        [Parameter(Mandatory = $true)][scriptblock]$FindInstance,
        # Receives the instance and returns one or more objects with State in, out or
        # unknown. Their Reason says what an 'out' means; without one it is logged-out.
        [Parameter(Mandatory = $true)][scriptblock]$FindEvidence,
        # Only reported; $null means that it is not known.
        [AllowNull()][Nullable[bool]]$StartsAtSignIn
    )
    $state = 'unknown'
    $reason = $null
    $parts = @()
    $instance = $null
    try {
        $instance = & $FindInstance
        $ids = @(if ($instance) { $instance.Ids })
        if ($null -eq $Connections) { throw 'The network connections could not be read.' }
        $listeners = @($Connections | Where-Object { $_.State -eq 'Listen' -and $_.LocalPort -eq $Port })
        # Without a listener there is nothing to connect to, and trying takes two seconds.
        $answers = $listeners.Count -gt 0 -and (Test-PortListening -Port $Port)
        $owned = $answers -and @($listeners | Where-Object { $ids -contains [int]$_.OwningProcess }).Count -gt 0
        if (-not $instance) { $parts += 'not running' }
        elseif ($instance.Since) { $parts += 'runs since ' + $instance.Since.ToString('yyyy-MM-dd HH:mm:ss') }
        else { $parts += 'runs, start time not known' }

        if ($owned) { $parts += "port $Port accepts connections" }
        elseif ($answers) { $parts += "port $Port answers, but not from this program as far as can be seen" }
        elseif ($instance) { $parts += "port $Port does not accept connections" }

        $evidence = @(if ($instance) { & $FindEvidence $instance })
        $parts += @($evidence | ForEach-Object { $_.Text })
        $out = @($evidence | Where-Object { $_.State -eq 'out' })
        if (-not $answers) {
            $state = 'missing'
            $reason = if ($instance) { 'port-closed' } else { 'not-running' }
        }
        elseif ($owned -and $out.Count) {
            $state = 'missing'
            # A failed login matters more than the connection that is gone with it.
            $reason = if (@($out | Where-Object { $_.Reason -ne 'session-lost' }).Count) { 'logged-out' } else { 'session-lost' }
        }
        elseif ($owned -and $evidence.Count -and $evidence.State -notcontains 'unknown') { $state = 'ok' }
    }
    catch {
        # The message can name private paths; the state is what callers need.
        $state = 'unknown'
        $reason = $null
        $parts += 'could not be checked completely'
    }
    $parts += if ($null -eq $StartsAtSignIn) { 'start at sign-in not known' }
    elseif ($StartsAtSignIn) { 'starts at sign-in' } else { 'does not start at sign-in' }
    return [pscustomobject]@{
        Name = $Name; State = $state; Reason = $reason; Port = $Port; Since = $(if ($instance) { $instance.Since })
        StartsAtSignIn = $StartsAtSignIn; Text = $parts -join '; '
    }
}

function Get-WorkspaceProgramStatus {
    # Programs of the CN and US groups, so a change in config/groups.psd1 shows here too.
    $groups = Import-PowerShellDataFile -LiteralPath (Join-Path $ProjectRoot 'config/groups.psd1')
    $apps = Import-PowerShellDataFile -LiteralPath (Join-Path $ProjectRoot 'config/apps.psd1')
    # These starters do not use the application table.
    $special = @{ excel = 'EXCEL'; tradingview = 'TradingView'; tws = 'tws', 'tws1' }
    $labels = @{ excel = 'Excel'; obs = 'OBS'; shinny = 'Q73N'; yongchun = 'AlgoMaster'; futubull = 'Futubull'
        schwab = 'thinkorswim'; tws = 'TWS'; tradingview = 'TradingView' }
    $keys = @($groups.cn) + @($groups.us) | ForEach-Object { if ($_ -match '^start-(.+)\.ps1$') { $Matches[1] } } | Select-Object -Unique
    foreach ($key in $keys) {
        $members = @(foreach ($group in 'cn', 'us') { if ($groups[$group] -contains "start-$key.ps1") { $group.ToUpperInvariant() } })
        $label = if ($labels.ContainsKey($key)) { $labels[$key] } else { $key }
        $state = 'unknown'
        $text = 'could not be checked'
        $instance = $null
        try {
            $names = if ($apps.ContainsKey($key)) { $apps[$key].ProcessName } else { $special[$key] }
            if ($names) {
                $instance = Get-RunningInstance -Name $names
                if ($key -eq 'tws') { $instance = Join-RunningInstance -Direct $instance -Hosted @(Get-IbcProcesses -Application Tws) }
                if (-not $instance) { $state = 'off'; $text = 'not running' }
                else {
                    $state = 'runs'
                    $text = if ($instance.Since) { 'runs since ' + $instance.Since.ToString('yyyy-MM-dd HH:mm:ss') } else { 'runs, start time not known' }
                }
            }
        }
        catch { $state = 'unknown' }
        [pscustomobject]@{ Name = $label; Groups = $members; State = $state; Since = $(if ($instance) { $instance.Since }); Text = $text }
    }
}

function Get-RootTask {
    # The scheduler's own interface: the same facts as Get-ScheduledTask, much faster.
    $service = New-Object -ComObject Schedule.Service
    $service.Connect()
    foreach ($task in $service.GetFolder('\').GetTasks(1)) {
        $definition = $task.Definition
        [pscustomobject]@{
            Name = $task.Name
            Enabled = [bool]$task.Enabled
            # Trigger type 9 is a sign-in; action type 0 runs a program.
            SignInTriggers = @(foreach ($trigger in $definition.Triggers) { if ($trigger.Type -eq 9) { [bool]$trigger.Enabled } })
            Arguments = @(foreach ($action in $definition.Actions) { if ($action.Type -eq 0) { $action.Arguments } }) -join ' '
        }
    }
}

function Get-SignInTask {
    # Tasks with a sign-in trigger that run a command of this project folder.
    $pattern = [regex]::Escape($ProjectRoot.TrimEnd('\')) + '[\\/](?<command>[\w-]+\.ps1)'
    foreach ($task in @(Get-RootTask)) {
        $match = [regex]::Match([string]$task.Arguments, $pattern, 'IgnoreCase')
        if (-not $match.Success -or -not $task.SignInTriggers.Count) { continue }
        $on = $task.Enabled -and $task.SignInTriggers -contains $true
        $command = $match.Groups['command'].Value
        [pscustomobject]@{ Name = $task.Name; State = $(if ($on) { 'on' } else { 'off' }); Command = $command; Text = "sign-in task for $command" }
    }
}

function Test-SignInStart {
    # A starter runs at sign-in when an enabled task calls it, or calls a group with it.
    param([Parameter(Mandatory = $true)][string]$Starter, [AllowEmptyCollection()][object[]]$Tasks = @())
    $groups = Import-PowerShellDataFile -LiteralPath (Join-Path $ProjectRoot 'config/groups.psd1')
    $groupCommands = @{ 'autostart-trading-apps.ps1' = 'all'; 'start-data-maintenance.ps1' = 'maintenance' }
    foreach ($task in @($Tasks | Where-Object { $_.State -eq 'on' })) {
        if ($task.Command -eq $Starter) { return $true }
        if ($groupCommands.ContainsKey($task.Command) -and $groups[$groupCommands[$task.Command]] -contains $Starter) { return $true }
    }
    return $false
}

$TradingWebsitePort = 8770

function Get-TradingWebsiteSetting {
    # Its folder and Linux user belong to this PC, so they are in a file that git ignores.
    param([string]$Path = (Join-Path $ProjectRoot 'config/local.psd1'))
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return }
    $setting = (Import-PowerShellDataFile -LiteralPath $Path -ErrorAction Stop).TradingWebsite
    if (-not $setting) { return }
    $patterns = [ordered]@{ Distribution = '^\w[\w.-]*$'; User = '^[a-z_][a-z0-9_-]*$'; Folder = '^/[^"\\]+$' }
    foreach ($key in $patterns.Keys) {
        if ([string]$setting[$key] -cnotmatch $patterns[$key]) { throw "TradingWebsite.$key in config/local.psd1 is missing or not valid." }
    }
    return [pscustomobject]@{ Distribution = $setting.Distribution; User = $setting.User; Folder = $setting.Folder }
}

function New-TradingWebsiteRequest {
    # Asks in the background, because Windows takes two seconds to refuse a closed port.
    param([string]$Url = "http://127.0.0.1:$TradingWebsitePort/")
    $client = New-Object Net.WebClient
    # A system proxy must not answer for this PC.
    $client.Proxy = $null
    return [pscustomobject]@{ Url = $Url; Client = $client; Task = $client.DownloadStringTaskAsync($Url); Clock = [Diagnostics.Stopwatch]::StartNew() }
}

function Get-TradingWebsiteStatus {
    # The time limit counts from the request. The page itself is only compared, never shown.
    param([Parameter(Mandatory = $true)]$Request, [int]$LimitMilliseconds = 2000)
    $url = $Request.Url.TrimEnd('/')
    $state = 'off'
    $text = "does not answer at $url"
    try {
        $left = [int][Math]::Max(0, $LimitMilliseconds - $Request.Clock.ElapsedMilliseconds)
        if ($Request.Task.Wait($left)) {
            $state = 'unknown'
            $text = "another page answers at $url"
            if ($Request.Task.Result -match '<title>Trading desk</title>') { $state = 'runs'; $text = "answers at $url" }
        }
    }
    catch {
        $failure = if ($Request.Task.Exception) { $Request.Task.Exception.InnerException }
        if ($failure -is [Net.WebException] -and $failure.Response) { $state = 'unknown'; $text = "answers with an error at $url" }
    }
    finally { $Request.Client.Dispose() }
    return [pscustomobject]@{ Name = 'Trading website'; State = $state; Url = $url; Text = $text }
}

function ConvertTo-StatusJson {
    # For other programs. Names and states here are a contract; the text is for people.
    param([Parameter(Mandatory = $true)]$Report)
    # The explicit $null matters: Windows PowerShell 5.1 writes an empty result as {}.
    $time = { param($Value) if ($Value) { ([datetime]$Value).ToString('yyyy-MM-ddTHH:mm:sszzz', [Globalization.CultureInfo]::InvariantCulture) } else { $null } }
    $document = [ordered]@{
        checkedAt = & $time (Get-Date)
        code = $Report.Code
        looks = $Report.Looks
        services = @($Report.Services | ForEach-Object {
                [ordered]@{ name = $_.Name; state = $_.State; reason = $_.Reason; port = $_.Port; since = & $time $_.Since; startsAtSignIn = $_.StartsAtSignIn; text = $_.Text } })
        programs = @($Report.Programs | ForEach-Object {
                [ordered]@{ name = $_.Name; groups = @($_.Groups); state = $_.State; since = & $time $_.Since } })
        # null when the website is not set up on this PC.
        website = if ($Report.Website) { [ordered]@{ name = $Report.Website.Name; state = $Report.Website.State; url = $Report.Website.Url } } else { $null }
        signInTasks = @($Report.Tasks | ForEach-Object { [ordered]@{ name = $_.Name; state = $_.State; command = $_.Command } })
    }
    return ConvertTo-Json -InputObject $document -Depth 4
}

function Get-StatusExitCode {
    # A closed CN or US program is normal and does not count; a failed check does.
    # Sign-in tasks say nothing about now, so they never count.
    param([Parameter(Mandatory = $true)][object[]]$Services, [AllowEmptyCollection()][object[]]$Programs = @())
    if (@($Services | Where-Object { $_.State -eq 'missing' }).Count) { return 1 }
    if (@(@($Services) + @($Programs) | Where-Object { $_.State -eq 'unknown' }).Count) { return 2 }
    return 0
}

function Get-StatusReport {
    # One complete look at everything.
    # The website is asked first and read last, so the slow checks run meanwhile.
    $website = $null
    $request = $null
    try { if (Get-TradingWebsiteSetting) { $request = New-TradingWebsiteRequest } }
    catch { $website = [pscustomobject]@{ Name = 'Trading website'; State = 'unknown'; Url = $null; Text = 'could not be checked; see config/local.psd1' } }
    # $null means that the tasks could not be read, unlike an empty list.
    try { $tasks = @(Get-SignInTask) } catch { $tasks = $null }
    $atSignIn = @{}
    foreach ($starter in 'start-ibgateway.ps1', 'start-futu-opend.ps1') {
        $atSignIn[$starter] = if ($null -ne $tasks) { Test-SignInStart -Starter $starter -Tasks $tasks }
    }
    try { $connections = Get-ConnectionSnapshot } catch { $connections = $null }
    $services = @(
        Get-DataServiceStatus -Name 'IB Gateway' -Port 4001 -Connections $connections -StartsAtSignIn $atSignIn['start-ibgateway.ps1'] -FindEvidence {
            param($Instance)
            Get-GatewayLogin -Since $Instance.Since
            Get-GatewayConnection -ProcessIds $Instance.Ids -Connections $connections
        } -FindInstance {
            # Live instance only; the path selects the process and the file is not opened.
            $hosted = @(Get-IbcGatewayProcesses -ConfigPath (Join-Path $ProjectRoot 'secrets/ibc-config.ini'))
            Join-RunningInstance -Direct (Get-RunningInstance -Name 'ibgateway', 'ibgateway1') -Hosted $hosted
        }
        Get-DataServiceStatus -Name 'Futu OpenD' -Port 11111 -Connections $connections -StartsAtSignIn $atSignIn['start-futu-opend.ps1'] -FindEvidence {
            param($Instance)
            Get-OpenDLogin -Since $Instance.Since
        } -FindInstance {
            Get-RunningInstance -Name 'Futu_OpenD'
        }
    )
    $programs = @(Get-WorkspaceProgramStatus)
    if ($request) { $website = Get-TradingWebsiteStatus -Request $request }
    return [pscustomobject]@{
        Code = Get-StatusExitCode -Services $services -Programs $programs
        Looks = 1
        Services = $services
        Programs = $programs
        # No data service: it never changes the code.
        Website = $website
        Tasks = @($tasks | Where-Object { $_ })
    }
}

function Get-SettledStatusReport {
    # IBKR resets the Gateway session about once or twice a day for some 20 seconds.
    # When nothing else is missing, look once more before calling it a failure.
    param([ValidateRange(1, 300)][int]$DelaySeconds = 30)
    $report = Get-StatusReport
    $missing = @($report.Services | Where-Object { $_.State -eq 'missing' })
    if ($missing.Count -eq 0 -or @($missing | Where-Object { $_.Reason -ne 'session-lost' }).Count) { return $report }
    Start-Sleep -Seconds $DelaySeconds
    $report = Get-StatusReport
    $report.Looks = 2
    return $report
}
