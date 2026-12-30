# UI-login workers run sequentially because they share the physical desktop.
. (Join-Path (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent) 'src/common.ps1')
# ZSQH first: the CN clients must be authenticated before the session opens.
# Futubull's own Automatic Login normally means no login screen appears, so cap
# its fallback wait instead of the worker's 300s default.
$workers = @(
    @{ Name = 'login-zsqh-clients.ps1'; ScriptArguments = @() }
    @{ Name = 'login-futubull.ps1'; ScriptArguments = @('-TimeoutSeconds', '90') }
)
$failures = @()
foreach ($worker in $workers) {
    try {
        $child = Start-ProjectScript -Name $worker.Name -ScriptArguments $worker.ScriptArguments -PassThru
        Wait-ProjectProcesses -Processes @($child) -TimeoutSeconds 600
    }
    # A timed-out worker may still own desktop input. Do not dispatch another.
    catch [TimeoutException] { throw }
    catch { $failures += $worker.Name }
}
if ($failures.Count) { throw "Login workers require attention: $($failures -join ', '). See local logs." }
