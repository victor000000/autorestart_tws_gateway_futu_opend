# Trading application launcher

See the [source version](VERSION) and the [0.0.4 release notes](docs/release-0.0.4.md).

Windows PowerShell scripts for launching CN and US trading workspaces, Futu OpenD, and IB Gateway. Run commands in an interactive Windows desktop under the user who owns the credentials.

## Quick start

Complete the [setup checklist](docs/setup.md). From the repository root in an existing **64-bit Windows PowerShell 5.1** session, run one group at a time. This example starts the US workspace and waits for its workers.

```powershell
.\start-us-market.ps1 -Wait
```

The CN and maintenance commands are `.\start-cn-market.ps1 -Wait` and `.\start-data-maintenance.ps1 -Wait`. From an interactive WSL shell with Windows interop enabled, pass a Windows path to the headless console host.

```bash
conhost.exe --headless powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass \
  -File "$(wslpath -w "$PWD/start-us-market.ps1")" -Wait
```

Bash receives the console host's exit status. Check the current run in the project logs for worker completion, login results and OBS recording. Automation that needs a numeric status should wait on the PowerShell process and read its exit code. [Logs and readiness](docs/operations.md#logs-and-readiness)

| Workspace | Applications |
| --- | --- |
| Maintenance | Futu OpenD + IB Gateway 10.51 + OBS (recording) |
| CN | Excel + OBS (recording) + 快期3/Q73N + 咏春大师2/AlgoMaster + wh6; ZSQH login worker |
| US | Excel + OBS (recording) + TWS 10.50 + thinkorswim + Futubull + TradingView; sequential Futubull/thinkorswim login workers |

Group membership is defined in [config/groups.psd1](config/groups.psd1). IBKR Desktop is a separate, manual-login application, launched with `start-ibkr-desktop.ps1`; it is not in the US group and does not expose the TWS API.

## Completion and session behavior

Market and maintenance commands return after dispatch unless `-Wait` is supplied. With `-Wait`, worker failures produce a nonzero exit; `-TimeoutSeconds` bounds the aggregate wait (default 600, range 1–3600). A timeout leaves workers and applications running. `autostart-trading-apps.ps1` launches the full group and **always waits**, even without `-Wait`.

Ordinary starters check for a process. The OpenD and Gateway starters also check listener ownership and a local TCP connection. Verify authentication, upstream connectivity and account permissions in the client. Existing processes are generally reused. Excel opens the newest non-lock `.xlsx` in `Documents/trading_logs` only when Excel is not already running.

Groups that list OBS request recording through its `--startrecording` switch. The starter reads the OBS log for the recording marker and output path. If OBS is open and idle, start recording in its existing window. An individual `start-obs.ps1 -NoRecord` skips the recording request and check.

`start-shinny.ps1`, `start-yongchun.ps1`, `start-schwab.ps1`, and `start-futubull.ps1` log the application in by default after they launch it; pass `-NoLogin` to skip the login worker. Individual starters reuse running clients. An explicit login worker can attempt authentication when the app needs it. A group passes `-NoLogin` to starters covered by its login worker. The ZSQH worker recognizes an existing 快期3 main window or a hidden 咏春大师2 login form. IBKR credential entry is handled by IBC when configured.

A new TWS launch refuses to proceed while IBKR Desktop is running. A new IBKR Desktop launch refuses to proceed while TWS or IB Gateway is running. Existing clients are preserved; explicitly stop the conflicting client only when intended. TWS and Gateway can still coexist locally, so shared credentials may cause an upstream session conflict. The full group includes both and does not serialize their IBKR logins.

Passkey, MFA, and Windows Security prompts require manual attention. GUI login workers need an idle desktop; unexpected screens are left for manual review. Worker completion alone does not prove every session authenticated.

## Common operations

| Command | Effect |
| --- | --- |
| `start-<app>.ps1` | Start an individual application; see [command reference](docs/operations.md#command-reference) |
| `stop-trading-apps.ps1 -Target Both` | Stop Futu OpenD and captured Gateway instances, including paper. `-Target Futu` selects OpenD alone. |
| `stop-extra-apps.ps1` | Stop configured auxiliary targets; preserve Excel/OBS |
| `restart-trading-apps.ps1` | Stop maintenance services, then dispatch the full group |
| `restart-all-apps.ps1` | Stop auxiliary targets and maintenance, then dispatch the full group |
| `show-gateway-window.ps1` | Show Futu OpenD/Gateway windows for manual attention |
| `update-ibkr-credentials.ps1` | Refresh the local IBKR credential copy from 1Password |

Stop/restart can force processes closed after a grace period. Finish unsaved work and review active sessions first. See [operations](docs/operations.md) for exact targets, task setup, logs, and troubleshooting.

## Documentation

- [Setup and first launch](docs/setup.md)
- [Operator commands, verification and recovery](docs/operations.md)
- [Architecture and readiness checks](docs/architecture.md#contracts-and-state-provenance)
- [Test dependencies and CI](docs/testing.md)
- [Release procedure and source rollback](docs/releasing.md)
- [Credential storage](secrets/README.txt)

## Development

Edit implementations under `scripts/` and shared helpers under `src/`; root `.ps1` files are generated compatibility entry points. Keep PowerShell source/data in UTF-8 **with BOM** for Windows PowerShell 5.1.

```powershell
# Explicit download of pinned project-local tools
.\tools\Install-TestDependencies.ps1

# Regenerate wrappers after changing a mapped command or its parameters
.\tools\Sync-EntryPoints.ps1

# Validate the resulting source and generated wrappers offline
.\tools\Test-Project.ps1
```

Production launchers use Windows PowerShell 5.1. CI validates offline behavior on Windows PowerShell 5.1 and PowerShell 7; it does not establish live vendor UI compatibility. See the [testing guide](docs/testing.md) before changing runtime behavior.
