# Release 0.0.4

Startup scripts launch Windows PowerShell 5.1 workers, including the Gateway tray helper, with `CreateNoWindow` and `-NonInteractive`.
The process returned to callers retains the exit code used by group waits.
Groups that use `-Wait` collect worker results against one deadline after dispatch. The tray can remain active after startup completes.

Offline tests start inert scripts inside a temporary directory with spaces and
verify the Windows launch settings, argument forwarding and exit codes. Run
the [validation commands](testing.md#run-validation) in Windows PowerShell 5.1
and PowerShell 7. The [workflow](../.github/workflows/ci.yml) publishes synthetic
reports from each engine. Use the [operations guide](operations.md) to verify
live application and session readiness.

## Updating an existing installation

Keep the checkout path used by local IBC batches and scheduled tasks when updating source. Inspect the registered action if startup points to an older checkout. Check the current group and app logs after an operator-requested launch. [Task and tray recovery](operations.md#tasks-tray-runtime-maintenance) · [Release and rollback procedure](releasing.md)
