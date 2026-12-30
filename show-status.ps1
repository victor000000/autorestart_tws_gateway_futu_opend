# Compatibility entry point. Edit the implementation, then run tools/Sync-EntryPoints.ps1.
param([switch]$Json, [switch]$SecondLook)
$ErrorActionPreference = 'Stop'
try {
    & (Join-Path $PSScriptRoot 'scripts/operations/show-status.ps1') @PSBoundParameters @args
    if (-not $?) { if ($LASTEXITCODE) { exit $LASTEXITCODE }; exit 2 }
}
catch {
    Write-Error $_ -ErrorAction Continue
    exit 2
}
