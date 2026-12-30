# Compatibility entry point. Edit the implementation, then run tools/Sync-EntryPoints.ps1.
param([ValidateSet('Futu', 'IBGateway', 'Both')][string]$Target = 'Both')
$ErrorActionPreference = 'Stop'
try {
    & (Join-Path $PSScriptRoot 'scripts/operations/stop-trading-apps.ps1') @PSBoundParameters @args
    if (-not $?) { if ($LASTEXITCODE) { exit $LASTEXITCODE }; exit 1 }
}
catch {
    Write-Error $_ -ErrorAction Continue
    exit 1
}
