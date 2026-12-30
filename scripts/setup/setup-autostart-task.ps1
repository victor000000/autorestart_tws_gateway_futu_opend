# Manually registers one logon task, DISABLED unless -Enable is explicitly supplied.
# TradingApps starts the full group; FutuOpenD starts only Futu OpenD.
# No Startup-folder fallback: that would silently bypass the disabled-by-default gate.
[CmdletBinding()]
param([switch]$Enable, [ValidateSet('TradingApps', 'FutuOpenD')][string]$Task = 'TradingApps')

. (Join-Path (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent) 'src/common.ps1')

function Register-TradingAutostartTask {
    [CmdletBinding()]
    param([switch]$Enable, [ValidateSet('TradingApps', 'FutuOpenD')][string]$Task = 'TradingApps')
    $ErrorActionPreference = 'Stop'
    # OpenD waits longer: its login needs the network and proxy that also start at sign-in.
    $plan = @{
        TradingApps = @{ Name = 'TradingApps-Autostart'; Command = 'autostart-trading-apps.ps1'; Options = ''; Delay = 'PT20S'
            Description = 'Starts configured trading apps after Windows logon (explicit opt-in).' }
        FutuOpenD = @{ Name = 'FutuOpenD-Logon'; Command = 'start-futu-opend.ps1'; Options = ' -TimeoutSeconds 900'; Delay = 'PT60S'
            Description = 'Starts Futu OpenD after Windows logon (explicit opt-in).' }
    }[$Task]
    $taskName = $plan.Name
    $psExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $scriptPath = Join-Path $ProjectRoot $plan.Command
    $arguments = "--headless `"$psExe`" -NoProfile -NonInteractive -ExecutionPolicy Bypass -File `"$scriptPath`"$($plan.Options)"
    $userId = [Security.Principal.WindowsIdentity]::GetCurrent().Name
    try {
        $action = New-ScheduledTaskAction -Execute (Join-Path $env:SystemRoot "System32\conhost.exe") -Argument $arguments -ErrorAction Stop
        $trigger = New-ScheduledTaskTrigger -AtLogOn -User $userId -ErrorAction Stop
        $trigger.Delay = $plan.Delay
        $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable -MultipleInstances IgnoreNew -ExecutionTimeLimit (New-TimeSpan -Hours 1) -ErrorAction Stop
        # Register with its intended state atomically, never briefly enable then disable.
        $settings.Enabled = [bool]$Enable
        $principal = New-ScheduledTaskPrincipal -UserId $userId -LogonType Interactive -RunLevel Limited -ErrorAction Stop
        Register-ScheduledTask -TaskName $taskName -Action $action -Trigger $trigger -Settings $settings -Principal $principal -Description $plan.Description -Force -ErrorAction Stop | Out-Null
        $state = if ($Enable) { 'enabled (explicit -Enable)' } else { 'disabled' }
        Write-AppLog "Scheduled task '$taskName' registered $state."
        Write-Host "Scheduled task '$taskName' registered $state."
    }
    catch {
        Write-Error "Scheduled task registration failed; no Startup shortcut was created. $($_.Exception.Message)" -ErrorAction Continue
        throw
    }
}

Register-TradingAutostartTask -Enable:$Enable -Task $Task
