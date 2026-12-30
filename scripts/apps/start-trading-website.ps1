# Starts our own trading website in Ubuntu (WSL) with a hidden window, only when asked:
# it is in no group and in no sign-in task. A website that already answers stays as it is.
[CmdletBinding()]
param([ValidateRange(1, 3600)][int]$TimeoutSeconds = 60)
. (Join-Path (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent) 'src/common.ps1')
. (Join-Path $ProjectRoot 'src/status.ps1')

$setting = Get-TradingWebsiteSetting
if (-not $setting) { throw 'The trading website is not set up on this PC. Add TradingWebsite to config/local.psd1; docs/setup.md shows how.' }
$status = Get-TradingWebsiteStatus -Request (New-TradingWebsiteRequest)
if ($status.State -eq 'runs') {
    Write-AppLog "The trading website already $($status.Text)." 'apps'
    return
}
if ($status.State -ne 'off') { throw "Nothing was started: $($status.Text)." }

# The login shell finds uv; exec leaves only the website running.
# wsl.exe takes a quoted option for a Linux command, so only the folder gets quotes; the
# two names were checked when the setting was read.
$arguments = '-d {0} -u {1} --cd {2} --exec bash -lc "exec uv run python -m desk"' -f
    $setting.Distribution, $setting.User, (ConvertTo-NativeArgument -Value $setting.Folder)
Write-AppLog 'Starting the trading website...' 'apps'
$process = Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\wsl.exe') -WindowStyle Hidden -PassThru -ErrorAction Stop -ArgumentList $arguments
$clock = [Diagnostics.Stopwatch]::StartNew()
do {
    $status = Get-TradingWebsiteStatus -Request (New-TradingWebsiteRequest)
    if ($status.State -eq 'runs') {
        Write-AppLog "The trading website $($status.Text)." 'apps'
        return
    }
    if ($process.HasExited) { throw 'The trading website ended before it answered. Start it in Ubuntu once to read the reason: uv run python -m desk' }
    Start-Sleep -Milliseconds 500
} while ($clock.Elapsed.TotalSeconds -lt $TimeoutSeconds)
throw "The trading website did not answer within $TimeoutSeconds seconds. It was left running; check again with show-status.ps1."
