# Testing and CI

[Documentation home](../README.md) · [Architecture](architecture.md)

## Run validation

Use 64-bit Windows PowerShell 5.1 and PowerShell 7 on Windows. From the repository root, provision the pinned modules once. The bootstrap downloads missing packages from PSGallery over HTTPS and writes them under `.tools/Modules`.

```powershell
.\tools\Install-TestDependencies.ps1
```

For offline use, supply an existing module directory to `Test-Project.ps1 -ModulesPath`. It must contain both `Pester/5.7.1/Pester.psd1` and `PSScriptAnalyzer/1.24.0/PSScriptAnalyzer.psd1` with the rest of their packages. The bootstrap also accepts `-ModulesPath`. An incomplete version directory produces an error identifying the affected package.

Run the full check once in each Windows shell. If a mapped command or its parameters changed, run `.\tools\Sync-EntryPoints.ps1` before validation and include the generated wrappers.

```powershell
.\tools\Test-Project.ps1
```

The runner verifies UTF-8 BOM and syntax, checks generated wrappers, checks documentation, runs PSScriptAnalyzer, and invokes the Pester suites under `tests/`. It fails on a missing pinned dependency, a failed check or an empty test run. The two synthetic NUnit reports are `test-results/pester-Desktop-5.xml` and `test-results/pester-Core-7.xml`.

For a quick offline documentation or wrapper check, use the commands below. Both work before installing test modules.

```powershell
.\tools\Test-Documentation.ps1
.\tools\Sync-EntryPoints.ps1 -Check
```

For example, run `.\tools\Test-Project.ps1 -ModulesPath 'C:\path\to\Modules'` after substituting the actual module directory.

The full runner also accepts `-SkipAnalyzer` and `-SkipTests` for diagnosis. CI runs the default checks. For a headless caller, collect the Windows test process’s exit code and its completion output. An outer `conhost.exe --headless` can exit successfully after a failed test process.

All PowerShell source/data files, including wrappers, use UTF-8 BOM. `.editorconfig` documents authoring defaults; `.gitattributes` preserves LF. Encoding checks operate on bytes because Chinese strings can be corrupted under 5.1 without causing a parser error.

## Isolation model

Unit tests use synthetic data, mocked process/CIM/network/credential boundaries, and disposable Pester TestDrive fixtures. CLI tests spawn harmless PowerShell children against sandbox copies of wrappers and inert fixture scripts. The worker launch cases verify no-console settings, argument forwarding, working directory, and both zero and nonzero exit codes. Pure native/UI predicates are compiled or inspected without injecting input or enumerating the desktop.

File-writing fixtures pass explicit TestDrive-derived paths. Pass a temporary launcher-log path explicitly. A script-scoped override can resolve to a different binding and overwrite a production log. Mock credential providers before invoking configuration creation; never use the real DPAPI store, 1Password, broker ports, registry, task scheduler, or vendor-app directories as fixtures.

No `-TestOnly` vendor-login command is used as a substitute for isolated unit tests. UI tests verify conservative decisions and rejected input; they do not establish that the current vendor screens match stored fingerprints.

## Suites

- `Documentation.Tests.ps1`: synthetic Markdown links/anchors, command references and non-executing PowerShell example parsing.
- `Structure.Tests.ps1`: manifest completeness, mapping containment, entry-point layout.
- `Core.Tests.ps1`: credential field selection, serialization, failure propagation, private-file publication, numeric discovery, process ownership, logging destination.
- `Compatibility.Tests.ps1`: group membership and login dispatch, no-console worker settings, argument quoting, worker exit aggregation and sandbox wrapper contracts.
- `Readiness.Tests.ps1`: fully faked Gateway controller and explicit temporary launcher-log fixtures.
- `Operations.Tests.ps1`: exact stop targets, captured-instance protection, restart gating, tray cleanup, fake scheduler/registry administration.
- `Obs.Tests.ps1`: recording markers, failures/recovery, output paths, file sharing and launch/reuse.
- `PaperGateway.Tests.ps1`: isolated credentials/config/port ownership, mutex and prepare-only behavior.
- `SessionPreservation.Tests.ps1`: mocked starter bodies reject conflicts before credentials/launch and reuse existing targets.
- `UiSafety.Tests.ps1`: fingerprint arithmetic/classification, target-window and input guards, conservative login contracts.

Counts are reported by the runner; assertions are behavior-oriented and are not a claim of full code coverage. Add a regression test before fixing another reproducible bug. Do not increase a fingerprint threshold merely to make a failing login appear to work.

## CI

The **Offline PowerShell checks** workflow runs on a push, a pull request or a manual dispatch. Its two jobs, **Windows / powershell** and **Windows / pwsh**, run on `windows-2022` with a 15-minute limit each. Each job bootstraps the pinned modules, then calls the default project runner. A newer run on the same ref can cancel its predecessor. Check the run’s commit SHA and wait for both jobs to finish successfully. [Workflow definition](../.github/workflows/ci.yml)

Each job can upload its synthetic NUnit XML from `test-results/*.xml`, including after a failure. Artifact retention is seven days. Keep deployment settings, logs, screenshots, local validation transcripts and dependency caches on the workstation. [Release procedure](releasing.md)

## Deployment boundary

Publishing source and running CI are separate from activating a Windows workspace. CI validates the source and synthetic fixtures. Vendor login, recording and API readiness require separate checks in the operator’s session. [Operations](operations.md#logs-and-readiness)

## Documentation validation

`tools/Test-Documentation.ps1` runs automatically from `tools/Test-Project.ps1` and can also run alone without downloading modules:

```powershell
.\tools\Test-Documentation.ps1
```

It checks inline relative Markdown links and heading anchors in root Markdown files and `docs/**/*.md`, and checks inline root-command and tool references exist. It never follows external URLs or opens credential/runtime files. Fenced code is excluded from link extraction; PowerShell examples are parser-reviewed or manually compared with parameter ASTs, never executed to prove a launch. Reference-style links, HTML anchors, network URLs and prose truth are outside this small checker; review them explicitly if introduced. The checker resolves repository paths and headings. Review option names against the public wrappers and check shell examples in their declared language.

Doc checks cannot establish current brokerage authentication, settings, CI availability, or account access. `-SkipTests` still runs encoding/parser, wrapper and documentation checks, but does not constitute full validation. Full CI acceptance remains the default runner on both Windows hosts at the exact published source tree.
