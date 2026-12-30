# Shows what runs and whether the data services are ready. It only looks: no start,
# stop, login, window, or log entry.
# Exit code: 0 both data services are ready, 1 one is missing, 2 not known.
[CmdletBinding()]
param([switch]$Json)

. (Join-Path (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent) 'src/common.ps1')
. (Join-Path $ProjectRoot 'src/status.ps1')

# $null means that the tasks could not be read, unlike an empty list.
try { $tasks = @(Get-SignInTask) } catch { $tasks = $null }
$atSignIn = @{}
foreach ($starter in 'start-ibgateway.ps1', 'start-futu-opend.ps1') {
    $atSignIn[$starter] = if ($null -ne $tasks) { Test-SignInStart -Starter $starter -Tasks $tasks }
}

$services = @(
    Get-DataServiceStatus -Name 'IB Gateway' -Port 4001 -StartsAtSignIn $atSignIn['start-ibgateway.ps1'] -FindEvidence {
        param($Instance)
        Get-GatewayLogin -Since $Instance.Since
        Get-GatewayConnection -ProcessIds $Instance.Ids
    } -FindInstance {
        # Live instance only; the path selects the process and the file is not opened.
        $hosted = @(Get-IbcGatewayProcesses -ConfigPath (Join-Path $ProjectRoot 'secrets/ibc-config.ini'))
        Join-RunningInstance -Direct (Get-RunningInstance -Name 'ibgateway', 'ibgateway1') -Hosted $hosted
    }
    Get-DataServiceStatus -Name 'Futu OpenD' -Port 11111 -StartsAtSignIn $atSignIn['start-futu-opend.ps1'] -FindEvidence {
        param($Instance)
        Get-OpenDLogin -Since $Instance.Since
    } -FindInstance {
        Get-RunningInstance -Name 'Futu_OpenD'
    }
)
$programs = @(Get-WorkspaceProgramStatus)
$code = Get-StatusExitCode -Services $services -Programs $programs
if ($Json) { ConvertTo-StatusJson -Code $code -Services $services -Programs $programs -Tasks @($tasks | Where-Object { $_ }) }
else {
    foreach ($line in $services + $programs + @($tasks | Where-Object { $_ })) {
        $name = if ($line.Groups) { "$($line.Name) ($($line.Groups -join ', '))" } else { $line.Name }
        '{0,-8} {1,-22} {2}' -f $line.State.ToUpperInvariant(), $name, $line.Text
    }
}
exit $code
