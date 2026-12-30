# Releasing the launcher

The release contains PowerShell source, configuration defaults, generated entry points, tests and guides. Wrapper generation is the build step when a command interface changes. Runtime installation and task registration are operator actions.

## Prepare the candidate

1. Use the release owner’s checkout of the existing project repository. Record the base revision and compare the intended changes with the current default branch. Keep the live desktop checkout and its uncommitted work in place.
2. Update the root version file, the README version line and the [change list](changes.md). Start the first line of the commit message with the version number, for example `0.0.5: ...`. Describe user-visible changes, prerequisites and recovery steps. Confirm the documented workspace membership against the candidate’s configuration. [Version](../VERSION) · [Group definitions](../config/groups.psd1)
3. Stage the reviewed paths explicitly. Include new implementations and their generated root wrappers. Check the staged filenames, content and file modes. Keep credentials, custom IBC batches, settings, runtime logs, screenshots, local test reports and publication receipts outside the source commit. The tracked credential README is public documentation.

```bash
git status --short --branch
git diff --cached --name-status
git diff --cached --summary
git diff --cached --check
```

## Validate and publish

1. Run the full project checks on the same candidate under Windows PowerShell 5.1 and PowerShell 7. A machine with the pinned modules can validate offline. If the candidate changes, validate the updated source. [Validation commands](testing.md#run-validation)
2. Commit the reviewed files and record `git rev-parse HEAD`. The release owner pushes the verified branch to the existing repository. If a push result is unclear, compare the remote ref with the recorded commit before retrying.
3. In Actions, open **Offline PowerShell checks** for the pushed SHA and check both Windows jobs. If merging creates a different commit on the default branch, verify the run for that commit as well. Share the source revision and public CI link. Keep local transcripts and machine-specific observations private. [Workflow](../.github/workflows/ci.yml)

## Recover a previous version

Identify the last known-good source revision and validate it in a separate checkout. Review the local IBC batch paths and the registered task’s action before directing either one to a different location. Preserve the operating user’s credential store, settings and recordings. A repository correction can use a reviewed revert on the publication branch and the same two CI jobs.

Source rollback leaves the current processes and brokerage sessions running. Check their state locally and obtain an explicit decision for any stop, restart or task replacement. [Operator recovery](operations.md#recovery-and-evidence-checklist)
