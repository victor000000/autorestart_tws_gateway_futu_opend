# Shows what runs and whether the data services are ready. It only looks: no start,
# stop, login, window, or log entry.
# Exit code: 0 both data services are ready, 1 one is missing, 2 not known.
# -SecondLook looks again after 30 seconds when only the IBKR session is missing.
[CmdletBinding()]
param([switch]$Json, [switch]$SecondLook)

. (Join-Path (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent) 'src/common.ps1')
. (Join-Path $ProjectRoot 'src/status.ps1')

$report = if ($SecondLook) { Get-SettledStatusReport } else { Get-StatusReport }
if ($Json) { ConvertTo-StatusJson -Report $report }
else {
    foreach ($line in $report.Services + $report.Programs + @($report.Website | Where-Object { $_ }) + $report.Tasks) {
        $name = if ($line.Groups) { "$($line.Name) ($($line.Groups -join ', '))" } else { $line.Name }
        '{0,-8} {1,-22} {2}' -f $line.State.ToUpperInvariant(), $name, $line.Text
    }
}
exit $report.Code
