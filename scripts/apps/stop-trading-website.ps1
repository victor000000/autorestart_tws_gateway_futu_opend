# Stops only our own trading website: the process that holds its port, runs its module
# and works in its folder. It asks once, like Ctrl+C, and never ends anything by force.
[CmdletBinding()]
param([ValidateRange(1, 3600)][int]$TimeoutSeconds = 30)
. (Join-Path (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent) 'src/common.ps1')
. (Join-Path $ProjectRoot 'src/status.ps1')

$setting = Get-TradingWebsiteSetting
if (-not $setting) { throw 'The trading website is not set up on this PC. Add TradingWebsite to config/local.psd1; docs/setup.md shows how.' }
$whoListens = 'ss', '-H', '-ltnp', 'sport', '=', ":$TradingWebsitePort"

$found = Invoke-LinuxCommand -Setting $setting -Command $whoListens
if ($found.ExitCode -ne 0) { throw 'Nothing was stopped: Ubuntu could not be asked who uses the port.' }
if (-not $found.Output.Count) {
    # A Windows program on the port is not visible in Ubuntu, but it answers here.
    $status = Get-TradingWebsiteStatus -Request (New-TradingWebsiteRequest)
    if ($status.State -ne 'off') { throw "Nothing was stopped: port $TradingWebsitePort belongs to a program outside Ubuntu." }
    Write-AppLog 'The trading website does not run; nothing to stop.' 'apps'
    return
}

$ids = @([regex]::Matches(($found.Output -join ' '), 'pid=(\d+)') | ForEach-Object { $_.Groups[1].Value } | Select-Object -Unique)
$own = $false
if ($ids.Count -eq 1) {
    $folder = Invoke-LinuxCommand -Setting $setting -Command 'test', "/proc/$($ids[0])/cwd", '-ef', $setting.Folder
    $module = Invoke-LinuxCommand -Setting $setting -Command 'ps', '-ww', '-o', 'args=', '-p', $ids[0]
    $own = $folder.ExitCode -eq 0 -and ($module.Output -join ' ') -match '(^|/)python[\d.]* -m desk( |$)'
}
if (-not $own) { throw "Nothing was stopped: port $TradingWebsitePort belongs to something else, not to the website in your settings." }

Write-AppLog 'Asking the trading website to stop...' 'apps'
if ((Invoke-LinuxCommand -Setting $setting -Command 'kill', '-INT', $ids[0]).ExitCode -ne 0) { throw 'The trading website could not be asked to stop.' }
$clock = [Diagnostics.Stopwatch]::StartNew()
do {
    # It closes the port first and saves its data after that, so wait for its end too.
    $running = Invoke-LinuxCommand -Setting $setting -Command 'test', '-e', "/proc/$($ids[0])"
    $port = Invoke-LinuxCommand -Setting $setting -Command $whoListens
    if ($running.ExitCode -eq 1 -and $port.ExitCode -eq 0 -and -not $port.Output.Count) {
        Write-AppLog "The trading website has stopped; port $TradingWebsitePort is free." 'apps'
        return
    }
    Start-Sleep -Milliseconds 300
} while ($clock.Elapsed.TotalSeconds -lt $TimeoutSeconds)
throw "The trading website did not stop within $TimeoutSeconds seconds. It was asked once and nothing was ended by force."
