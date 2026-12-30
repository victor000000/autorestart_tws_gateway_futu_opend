# Manually registers one logon task, DISABLED unless -Enable is explicitly supplied.
# TradingApps starts the full group; FutuOpenD starts only Futu OpenD.
# -Remove takes back the named task and touches no running program.
# No Startup-folder fallback: that would silently bypass the disabled-by-default gate.
[CmdletBinding()]
param([switch]$Enable, [ValidateSet('TradingApps', 'FutuOpenD')][string]$Task = 'TradingApps', [switch]$Remove)

. (Join-Path (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent) 'src/common.ps1')

function Get-AutostartTaskPlan {
    # One definition for registering and removing, so both mean the same task.
    param([Parameter(Mandatory = $true)][ValidateSet('TradingApps', 'FutuOpenD')][string]$Task)
    # OpenD waits longer: its login needs the network and proxy that also start at sign-in.
    $plan = @{
        TradingApps = @{ Name = 'TradingApps-Autostart'; Command = 'autostart-trading-apps.ps1'; Options = ''; Delay = 'PT20S'
            Description = 'Starts configured trading apps after Windows logon (explicit opt-in).' }
        FutuOpenD = @{ Name = 'FutuOpenD-Logon'; Command = 'start-futu-opend.ps1'; Options = ' -TimeoutSeconds 900'; Delay = 'PT60S'
            Description = 'Starts Futu OpenD after Windows logon (explicit opt-in).' }
    }[$Task]
    $psExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $scriptPath = Join-Path $ProjectRoot $plan.Command
    $plan.Execute = Join-Path $env:SystemRoot 'System32\conhost.exe'
    $plan.Arguments = "--headless `"$psExe`" -NoProfile -NonInteractive -ExecutionPolicy Bypass -File `"$scriptPath`"$($plan.Options)"
    return $plan
}

function Register-TradingAutostartTask {
    [CmdletBinding()]
    param([switch]$Enable, [ValidateSet('TradingApps', 'FutuOpenD')][string]$Task = 'TradingApps')
    $ErrorActionPreference = 'Stop'
    $plan = Get-AutostartTaskPlan -Task $Task
    $userId = [Security.Principal.WindowsIdentity]::GetCurrent().Name
    try {
        $action = New-ScheduledTaskAction -Execute $plan.Execute -Argument $plan.Arguments -ErrorAction Stop
        $trigger = New-ScheduledTaskTrigger -AtLogOn -User $userId -ErrorAction Stop
        $trigger.Delay = $plan.Delay
        $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable -MultipleInstances IgnoreNew -ExecutionTimeLimit (New-TimeSpan -Hours 1) -ErrorAction Stop
        # Register with its intended state atomically, never briefly enable then disable.
        $settings.Enabled = [bool]$Enable
        $principal = New-ScheduledTaskPrincipal -UserId $userId -LogonType Interactive -RunLevel Limited -ErrorAction Stop
        Register-ScheduledTask -TaskName $plan.Name -Action $action -Trigger $trigger -Settings $settings -Principal $principal -Description $plan.Description -Force -ErrorAction Stop | Out-Null
        $state = if ($Enable) { 'enabled (explicit -Enable)' } else { 'disabled' }
        # Write-AppLog also prints the line.
        Write-AppLog "Scheduled task '$($plan.Name)' registered $state."
    }
    catch {
        Write-Error "Scheduled task registration failed; no Startup shortcut was created. $($_.Exception.Message)" -ErrorAction Continue
        throw
    }
}

function Unregister-TradingAutostartTask {
    # Only an exact match is this project's task. A changed or foreign one stays.
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][ValidateSet('TradingApps', 'FutuOpenD')][string]$Task)
    $ErrorActionPreference = 'Stop'
    $plan = Get-AutostartTaskPlan -Task $Task
    $found = @(Get-ScheduledTask -TaskPath '\' -ErrorAction Stop | Where-Object { $_.TaskName -eq $plan.Name })
    if ($found.Count -eq 0) {
        Write-Host "There is no scheduled task '$($plan.Name)'; nothing to remove."
        return
    }
    $actions = @($found[0].Actions)
    if ($actions.Count -ne 1 -or $actions[0].Execute -ne $plan.Execute -or $actions[0].Arguments -ne $plan.Arguments) {
        throw "The scheduled task '$($plan.Name)' does not run the command that this project registers from this folder. It was left as it is; check it in Task Scheduler."
    }
    Unregister-ScheduledTask -TaskName $plan.Name -TaskPath '\' -Confirm:$false -ErrorAction Stop
    Write-AppLog "Scheduled task '$($plan.Name)' removed. Running programs were not touched."
}

if ($Remove) {
    if ($Enable) { throw 'Use either -Enable or -Remove.' }
    # The default task is for registering; removing must name its task.
    if (-not $PSBoundParameters.ContainsKey('Task')) { throw 'Name the task to remove: -Task FutuOpenD or -Task TradingApps.' }
    Unregister-TradingAutostartTask -Task $Task
}
else { Register-TradingAutostartTask -Enable:$Enable -Task $Task }
