# Operations and security boundaries

[Documentation home](../README.md) · [Setup](setup.md) · [Testing](testing.md)

## Command reference

Run from the repository root in 64-bit Windows PowerShell 5.1, for example `.\start-us-market.ps1 -Wait`. Root entry points preserve existing shortcuts and task paths.

| Command | Scope / options |
| --- | --- |
| `start-data-maintenance.ps1` | Futu OpenD + Gateway + OBS recording |
| `start-cn-market.ps1` | CN apps + ZSQH login worker |
| `start-us-market.ps1` | US apps including TWS + sequential Futubull/thinkorswim login workers |
| `autostart-extra-apps.ps1` | Extra group from `config/groups.psd1`; includes TWS, excludes API services and group login coordinators; individual starters may dispatch login workers |
| `autostart-trading-apps.ps1` | Full group: maintenance + extra apps; does not include group login coordinators; individual starters may dispatch login workers; always waits |
| `complete-us-login.ps1` | Futubull then thinkorswim login workers; waits for each; does not launch the apps |
| `start-ibgateway.ps1` | `-TimeoutSeconds 300` default; `-UseDirectExe` for manual live login; `-Paper` and optional `-PrepareOnly` for dedicated paper mode |
| `start-futu-opend.ps1` | `-TimeoutSeconds 180` default |
| `start-tws.ps1` | `-TimeoutSeconds 60` default; `-UseDirectExe` for manual login |
| `start-ibkr-desktop.ps1` | Standalone; `-InstallDir 'C:\ntws'`, `-TimeoutSeconds 60` defaults |
| Other individual starters | `start-excel`, `start-obs`, `start-schwab`, `start-futubull`, `start-tradingview`, `start-shinny`, `start-yongchun`, `start-wh6`, `start-doublecmd` (all `.ps1`) |
| `start-obs.ps1` | Starts OBS and begins recording with OBS's `--startrecording` switch; `-NoRecord` starts OBS without recording |
| `stop-trading-apps.ps1` | `-Target Both` default; accepts `Futu` or `IBGateway` |
| `stop-extra-apps.ps1` | Auxiliary targets listed under [stop and restart](#stop-and-restart) |
| `restart-trading-apps.ps1` | Stop maintenance only, then dispatch `autostart-trading-apps.ps1` |
| `restart-all-apps.ps1` | Stop auxiliary targets and maintenance, then dispatch `autostart-trading-apps.ps1` |
| `show-gateway-window.ps1` | Restore Futu OpenD and Gateway windows |
| `gateway-tray.ps1` | Gateway tray helper; also started after Gateway readiness |

Market, maintenance, and extra group commands accept `-Wait` and `-TimeoutSeconds` (default 600, range 1–3600). Without `-Wait`, success means dispatch only. The full-group command accepts these parameters but forces waiting even with `-Wait:$false`. The aggregate timer starts after dispatch. A timeout leaves unfinished workers and applications running. Restart commands dispatch that full-group worker asynchronously, so their return does not confirm startup completion.

`start-shinny.ps1`, `start-yongchun.ps1`, `start-schwab.ps1`, and `start-futubull.ps1` run their login worker by default after launching the application; `-NoLogin` skips it. The app is only logged in when this call actually launched it — an already-running application is left alone (run `login-zsqh-clients.ps1`, `login-thinkorswim.ps1`, or `login-futubull.ps1` directly instead). Group dispatch adds `-NoLogin` for starters whose application is already covered by a login worker in that group ([config/logins.psd1](../config/logins.psd1)), to avoid duplicate ownership inside that group. Separate concurrent group invocations can still contend for the shared desktop input lock. Re-running a group whose clients are already authenticated stays successful: the ZSQH worker recognizes 快期3 by its live main window and 咏春大师2 by its login form being hidden to the tray, and sends no input in either case.

Workers launch in separate Windows PowerShell processes with a short stagger. Membership order is not a dependency/readiness barrier. Only the US login coordinator explicitly serializes its two login workers. Do not run competing GUI login workflows at once.

Starting a workspace also starts OBS recording. `start-obs.ps1` verifies the start in the OBS log instead of assuming it, and an OBS that is already running cannot be told to record from its command line: when it is not recording, the starter fails rather than reporting a start that did not happen.

## Logs and readiness

| Location | Use |
| --- | --- |
| `logs/apps.log` | Group dispatch and completion, TWS launch or reuse, ordinary launches, auxiliary stops, Gateway tray and OBS recording |
| `logs/zsqh-login.log` | 快期3/Q73N and 咏春大师2/AlgoMaster login observations |
| `logs/futunn-login.log` | Futubull login attempt and whether its workspace could be verified |
| `logs/thinkorswim-login.log` | thinkorswim login steps and requests for manual attention |
| `%APPDATA%\obs-studio\logs\*.txt` | OBS's own log; `start-obs.ps1` reads its Recording Start/Stop markers and output path to verify recording |
| `logs/ibgateway.log` | Live Gateway launch route and port 4001 readiness |
| `logs/ibgateway-paper.log` | Dedicated paper Gateway preparation and port 4002 readiness |
| `logs/futu-opend.log` | OpenD readiness and window handling |
| `logs/autostart.log` | Default shared log, maintenance stops and task administration |
| `logs/ibc/` | Locally configured IBC diagnostics |
| `C:\Jts\ibgateway\1051\launcher.log` | Vendor Gateway authentication log at the default install |
| Other files under `logs/` | App-specific login logs and opt-in diagnostic captures |

Compare timestamps with the start of the command under investigation. For a waited group, look for the matching group’s `workers finished` entry. For a group that includes OBS, `OBS recording started` records a new recording and `OBS is already running and recording` records reuse. Both carry the output path in the local log.

```powershell
Get-Content .\logs\apps.log -Tail 60
Get-Content .\logs\ibgateway.log -Tail 60
```

Report application launch, API readiness, brokerage authentication and OBS recording from their respective checks. Futubull can exit successfully after observing an unrecognized screen without sending input. Verify the session in the client when its worker reports an unverified state. Keep runtime output and screenshots on the workstation.

## Troubleshooting

| Symptom | Check / next action |
| --- | --- |
| Group returns immediately | Check this run’s timestamps and workers first. Use `-Wait` on the next requested launch after the existing group finishes. |
| 快期3/Q73N does not start | Check `%APPDATA%\Q73N_cnzsqh_3_standard\dir.xml`: `<current>` names the installed build, while a newer directory can hold only an unsigned upgrade stub. See [install paths](setup.md#install-paths-and-configuration). |
| Wait times out | Inspect visible login/passkey/MFA prompts and app logs. Workers remain running; a retry is not cancellation. |
| Gateway/OpenD process exists but readiness fails | Verify login and configured API port, then check listener ownership. Another process using 4001/11111 does not count. |
| IBKR session is displaced | Choose the required IBKR product. TWS refuses a new launch while Desktop runs; Desktop refuses a new launch while TWS/Gateway runs. Existing clients are preserved. Gateway does not evict competing apps locally. The full group can launch Gateway and TWS concurrently. |
| Executable missing or wrong version starts | Compare [install defaults](setup.md#install-paths-and-configuration) with actual installs and customized IBC paths. |
| Credential store unavailable after moving user/machine | DPAPI is bound to its Windows context. Recreate the IBKR entry with the updater under the intended user; do not print or hand-copy decrypted secrets. |
| IBC config write fails | Check private-folder permissions and credential validity. Failed publication is an error; do not make the folder broadly writable. |
| GUI worker declines input or login is unverified | Complete login manually; inspect the app-specific log. Do not loosen fingerprints or repeatedly guess clicks. |
| OBS is running but not recording | Start recording in the existing OBS session and confirm the output in OBS. Leave the recorder open. Use `-NoRecord` only for a deliberate individual start without a recording requirement. |
| Hidden Gateway prompt | Run `.\show-gateway-window.ps1`; complete authentication manually. |
| Stopped process returns | Review local IBC/external watchdog settings. Unknown replacement processes are not swept up by shutdown. |
| Scheduled startup does not run | Check the task state, registered action and last run time using the commands below. Registration defaults to disabled. The trigger is the registering user’s logon with a 20-second delay. |
| Validation says pinned modules are missing | Explicitly run `tools/Install-TestDependencies.ps1`, then retry `tools/Test-Project.ps1`. See [testing](testing.md). |

## Manual authentication stays manual

IBC can fill IB Gateway/TWS credentials, but passkey/Windows Security confirmation is manual. IBKR Desktop has no IBC integration; its password and passkey remain manual. Futubull's own Automatic Login is preferred and does not automatically unlock trading.

thinkorswim login is permitted only when a uniquely classified login step is visible at the expected size. GUI input checks exact root-window identity, geometry, bounds, foreground state and input counts; the state is rechecked near injection. Login scripts share a nonblocking mutex. These checks reduce risk but cannot make global mouse/keyboard input atomic with a screenshot. Avoid interacting with the desktop during GUI login; unexpected screens require manual attention, not repeated guessed clicks.

`login-thinkorswim.ps1 -TestOnly` observes the current form without bringing or resizing it. Diagnostic screenshots are opt-in using `-CaptureDiagnostics` and remain private under `logs/`. The ZSQH worker verifies the requested account before submission and no longer treats UI-provider errors as authentication success. Unexposed account controls may require manual login rather than an unsafe remembered-account assumption.

Futubull has no committed, verified workspace fingerprint. Its fallback can recognize and submit a known login form once, but without a supplied `-MainScreenFingerprint` cannot positively certify the resulting workspace. A pre-existing unrecognized workspace is left untouched and logged as unverified. After an attempted login, an unverified result fails so `-Wait` can surface manual attention. Do not pass an arbitrary fingerprint to silence that failure.

## Credentials

- `secrets/credentials.sec`: CurrentUser DPAPI; usable only under the appropriate Windows user/machine context.
- `secrets/ibc-config.ini`: plaintext required by IBC; restrictive user/SYSTEM DACL and atomic publication on new writes. It persists for supervisor restarts. Ignore rules are not encryption and do not prevent the same Windows user or administrators from reading data.
- Config rendering escapes Java Properties, preserves Unicode via escapes, and rejects values IBC would trim/change. Logs identify the credential source but never the value.
- Password comparisons during credential refresh are case-sensitive. Failed publication or readback is a failure, not a successful update.
- `show-credentials.ps1` is a deliberate secret-printing tool. Do not run it in a shared terminal, transcript, automated test, or CI job.
- `type-secret.ps1` is manual input into the selected desktop context. A missing username never falls back to notes/password. Do not use it as unattended startup automation.
- Windows auto-logon administration writes a password to Winlogon registry data. It is independent of project DPAPI storage and is not enabled or changed by this refactor.

## Stop and restart

Auxiliary stops include TradingView, thinkorswim, wh6, AlgoMaster, Q73N, Futubull, and IBKR Desktop. Excel/OBS are deliberately protected. Standalone TWS/Double Commander are not implicitly included in auxiliary stop policy. Captured process IDs and start times are revalidated; new/reused identities are not swept up by a later name match. IBC Java identities require the exact main-class marker.

The `IBGateway` and `Both` targets collect direct Gateway processes and every IBC Gateway process with the matching main class. That selection includes live and dedicated paper Gateways. Both restart commands use `-Target Both` and then dispatch the full group. Check the scope before authorizing any stop when both environments are running.

Graceful closure is attempted before the existing bounded force phase. Force can lose unsaved application state or disconnect clients; use these commands only when intended. Root wrappers preserve errors, and restart launch is cancelled if a stop fails.

A local IBC batch or external watchdog may respawn a stopped process. The scripts do not indiscriminately kill cmd/Java/powershell parents or unknown replacement processes. Review the supervisor configuration manually if a restart does not stay stopped. TWS/Desktop/Gateway sharing an IBKR login can displace one another's sessions; do not assume simultaneous sessions are supported. Before a new launch, TWS rejects a running Desktop and Desktop rejects running TWS/Gateway sessions. These guards do not close clients. Already-running target applications are reused. TWS and Gateway do not block one another locally; no global mutex prevents an external launcher racing a conflict check. Shared-credential conflicts can therefore still occur, particularly in the full group.

## Tasks, tray, runtime maintenance

Read the current task settings under the Windows user who registered it.

```powershell
$task = Get-ScheduledTask -TaskName 'TradingApps-Autostart'
$task | Select-Object TaskName, State
$task.Actions | Select-Object Execute, Arguments
Get-ScheduledTaskInfo -TaskName $task.TaskName | Select-Object LastRunTime, LastTaskResult
```

Compare the action and its path with the intended checkout. `LastTaskResult` reports the registered executable’s exit status. If an installation uses `conhost.exe --headless` as the task action, it can report zero after a PowerShell worker fails. Match the run time to the group completion and app logs. Keep task output local.

Running the manual setup command creates or replaces `TradingApps-Autostart` using an interactive current-user logon trigger, a 20-second delay, and limited privileges. The task launches the full group and is disabled unless explicitly passed `-Enable`; registration errors terminate instead of creating an unexpected Startup shortcut.

The tray helper reports expected-process/listener presence, not brokerage health. Exit removes only the helper/icon and restores relevant windows; it does not stop Gateway. New icons may be hidden by Windows under the tray overflow chevron. Promote through Windows Taskbar settings if desired; registry promotion hacks are not used.

The ignored IBC runtime contains locally customized absolute paths. Back it up privately before updates or moving the repository; a fresh upstream extraction is not necessarily equivalent. Keep private diagnostics and runtime backups outside Git.

### Dedicated paper Gateway

`start-ibgateway.ps1 -Paper -PrepareOnly` prepares the dedicated instance without
launching an application or opening a login window. It uses only the encrypted
`ibkr_tws_gateway_paper` entry and writes the ignored paper config/batch. Missing
paper credentials fail closed; live credentials and 1Password fallback are
forbidden for paper mode. `-UseDirectExe` is rejected with `-Paper`.

`start-ibgateway.ps1 -Paper` launches that instance on **4002**, using
`ibc/settings-paper` and `logs/ibc-paper`. The live config, settings, logs,
processes, port 4001, and tray are not reused or altered. Process readiness
requires the exact paper config argument and ownership of port 4002. A different
process on 4002 causes a failure before any config write. An already-running
paper instance is never reconfigured. Concurrent starts are serialized.

The generated configuration uses `ExistingSessionDetectedAction=secondary`, so
an account-session conflict terminates the new session instead of displacing an
existing one. The API starts **read-only**, and second-factor timeout retries are
disabled. Authentication/passkey and any first-time prompts remain manual. An
explicit start may show Gateway UI; use `-PrepareOnly` for headless preparation.
No application is launched during offline validation.

Listener readiness does not establish account identity. Before changing a
consumer's saved port, use a read-only managedAccounts probe and require the
entire result to equal its existing expected paper account list. Never change
that allowlist to fit the observed session. Enabling order submission is a
separate explicit operator decision; this preparation does not enable it.

If paper Gateway starts again after a stop, inspect the locally configured supervisor. Confirm the intended instance and its owner before changing a scheduled task or service.

The separate settings/log directories follow the
[IBC multiple-instance guidance](https://github.com/IbcAlpha/IBC/blob/master/userguide.md#multiple-ibc-instances).

## Recovery and evidence checklist

1. Record the original command, its exit, group/app log timestamps and failing worker. Read logs before repeating a start. A wait timeout leaves its workers running and may hide a later success.
2. Establish each application's process state, then owned API readiness where relevant, then authentication/account state. Treat absent or stale evidence as unknown. Project logs are append-only text, not an account-state database.
3. Inspect manual passkey/MFA prompts and app-specific errors. Let the existing worker finish when possible. Do not loop credential submission or increase fingerprint tolerances to obtain a zero exit.
4. If a client is already running, preserve it. Request an explicit stop/restart only when required operationally; a start request does not authorize eviction. Never restart OBS to force recording. An already-running recording is accepted only when its newest log reports recording with an output path and no failure.
5. After a failure, verify successful workers independently. Aggregate failure is not rollback: OpenD/Gateway can be healthy while OBS or another worker failed. Restarting the whole workspace can repeat already-completed actions.

For a source rollback, validate the chosen revision in a separate checkout and review the local IBC paths and registered task before switching. Preserve open sessions and recordings while diagnosing the incident. [Source rollback](releasing.md#recover-a-previous-version)

### Other public tools and administrative commands

The complete command-to-source mapping is [entrypoints.psd1](../config/entrypoints.psd1). Inspect parameter declarations without invoking script bodies (PowerShell `Get-Command .\start-ibgateway.ps1 -Syntax` reads command metadata). Helpers imported with dot-sourcing are internal libraries, not stable external APIs.

| Commands | Effect and boundary |
| --- | --- |
| `login-futubull.ps1`, `login-thinkorswim.ps1`, `login-zsqh-clients.ps1` | Use one authentication worker at a time in the intended idle desktop. Futubull and thinkorswim support `-TestOnly`. ZSQH accepts `-Apps Both`, `-Apps Q73N` or `-Apps AlgoMaster` and can submit credentials. |
| `update-ibkr-credentials.ps1` | Copies the configured live IBKR item into CurrentUser DPAPI storage; may require 1Password authorization. |
| `setup-autostart-task.ps1` | Explicit task registration/replacement; disabled unless `-Enable`. |
| `enable-win-autologon.ps1` | Elevated manual registry administration; `-Disable` disables/removes relevant stored state. Never part of launch or CI. |
| `capture-window.ps1` | Requires `-Hwnd` and `-Out`; writes a potentially sensitive image. |
| `uia-list.ps1`, `uia-helper.ps1` | Desktop UI inspection; helper `-Invoke` can act on a matching element and requires a positive `-ProcessId`. Not a validation command. |
| `show-credentials.ps1`, `type-secret.ps1` | Sensitive manual tools; one prints secrets and one injects a selected field into the focused window. Never run to audit docs or CI. |
| `common.ps1`, `ui-input.ps1`, `window-util.ps1` | Dot-source compatibility bridges; not application startup commands. |

## Recording limits

Recording confirmation is an OBS log observation, not a live WebSocket query. The new-process path ignores pre-existing log files; the existing-process path chooses the newest OBS log. A process that dies without a final stop/failure marker, or a mismatched newest log, can leave stale evidence. Verify the OBS UI when operational certainty is required. The launcher does not pause/resume recording or control an already-running OBS through input. `-NoRecord` bypasses recording verification for an individual start only; workspace groups do not pass it.
