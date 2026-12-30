# Compatibility entry point. Edit the implementation, then run tools/Sync-EntryPoints.ps1.
param([switch]$Enable, [ValidateSet('TradingApps', 'FutuOpenD')][string]$Task = 'TradingApps', [switch]$Remove)
$ErrorActionPreference = 'Stop'
try {
    & (Join-Path $PSScriptRoot 'scripts/setup/setup-autostart-task.ps1') @PSBoundParameters @args
    if (-not $?) { if ($LASTEXITCODE) { exit $LASTEXITCODE }; exit 1 }
}
catch {
    Write-Error $_ -ErrorAction Continue
    exit 1
}
