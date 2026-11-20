# Release 0.0.4

The launcher starts PowerShell workers noninteractively with no console window.
The process returned to callers retains the exit code used by group waits.
The existing dispatch order and wait deadlines apply.

Offline tests start inert scripts inside a temporary directory with spaces and
verify the Windows launch settings, argument forwarding and exit codes. Run
the [validation commands](testing.md#run-validation) in Windows PowerShell 5.1
and PowerShell 7. The [workflow](../.github/workflows/ci.yml) publishes synthetic
reports from each engine. Use the [operations guide](operations.md) to verify
live application and session readiness.
