# Compatibility entry point. Edit the implementation, then run tools/Sync-EntryPoints.ps1.
param(
    [ValidateRange(1, 3600)][int]$TimeoutSeconds = 60,
    [ValidateRange(1, 65535)][int]$ProxyPort,
    [ValidateNotNullOrEmpty()][Net.IPAddress[]]$TradingHost,
    [ValidateNotNullOrEmpty()][string]$RouteInterface,
    # Groups that dispatch a covering login worker pass -NoLogin.
    [switch]$NoLogin
)
$ErrorActionPreference = 'Stop'
try {
    & (Join-Path $PSScriptRoot 'scripts/apps/start-yongchun.ps1') @PSBoundParameters @args
    if (-not $?) { if ($LASTEXITCODE) { exit $LASTEXITCODE }; exit 1 }
}
catch {
    Write-Error $_ -ErrorAction Continue
    exit 1
}
