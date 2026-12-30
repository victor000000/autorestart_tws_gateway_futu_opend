# Compatibility entry point. Edit the implementation, then run tools/Sync-EntryPoints.ps1.
param([ValidateRange(1, 3600)][int]$TimeoutSeconds = 60)
$ErrorActionPreference = 'Stop'
try {
    & (Join-Path $PSScriptRoot 'scripts/apps/start-trading-website.ps1') @PSBoundParameters @args
    if (-not $?) { if ($LASTEXITCODE) { exit $LASTEXITCODE }; exit 1 }
}
catch {
    Write-Error $_ -ErrorAction Continue
    exit 1
}
