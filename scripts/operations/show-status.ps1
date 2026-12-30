# Shows what runs and whether the data services are ready. It only looks: no start,
# stop, login, window, or log entry.
# Exit code: 0 both data services are ready, 1 one is missing, 2 not known.
[CmdletBinding()]
param()

. (Join-Path (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent) 'src/common.ps1')
. (Join-Path $ProjectRoot 'src/status.ps1')

$services = @(
    Get-DataServiceStatus -Name 'IB Gateway' -Port 4001 -FindEvidence {
        param($Instance)
        Get-GatewayLogin -Since $Instance.Since
        Get-GatewayConnection -ProcessIds $Instance.Ids
    } -FindInstance {
        # Live instance only; the path selects the process and the file is not opened.
        $hosted = @(Get-IbcGatewayProcesses -ConfigPath (Join-Path $ProjectRoot 'secrets/ibc-config.ini'))
        Join-RunningInstance -Direct (Get-RunningInstance -Name 'ibgateway', 'ibgateway1') -Hosted $hosted
    }
    Get-DataServiceStatus -Name 'Futu OpenD' -Port 11111 -FindEvidence {
        param($Instance)
        Get-OpenDLogin -Since $Instance.Since
    } -FindInstance {
        Get-RunningInstance -Name 'Futu_OpenD'
    }
)
$programs = @(Get-WorkspaceProgramStatus)
foreach ($line in $services + $programs) {
    '{0,-8} {1,-22} {2}' -f $line.State.ToUpperInvariant(), $line.Name, $line.Text
}
exit (Get-StatusExitCode -Services $services -Programs $programs)
