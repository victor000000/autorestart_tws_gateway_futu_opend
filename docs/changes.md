# Changes by version

Newest first. The number in the root [VERSION](../VERSION) file is the current source version. A version here describes source changes; it does not say that the change was published or that a running client uses it.

## 0.0.15

- `stop-trading-website.ps1` stops our own trading website. It checks port, module and folder, asks once like Ctrl+C, waits until the data is saved, and never ends anything by force.

## 0.0.14

- `show-status.ps1` shows whether our own trading website answers. It is no data service and never changes the exit code.
- `start-trading-website.ps1` starts it in Ubuntu (WSL) with a hidden window when asked. It is in no group and no sign-in task.
- Values of one PC, such as its folder and Linux user, go into `config/local.psd1`, which Git ignores.

## 0.0.13

- `show-status.ps1` takes about 3 seconds instead of 6. All its checks share one query of the network connections, and it reads the sign-in tasks from the scheduler directly.

## 0.0.12

- `show-status.ps1 -SecondLook` looks again after 30 seconds when only the IBKR session is missing, so IBKR's short daily reset does not count as a failure.
- The JSON output says why a service is missing (`reason`) and how often the command looked (`looks`).

## 0.0.11

- `setup-autostart-task.ps1 -Task FutuOpenD -Remove` takes the sign-in task back. It removes only a task with the name and command that this project registers.
- Removed an older Gateway login check that no command used.

## 0.0.10

- `setup-autostart-task.ps1 -Task FutuOpenD` can register a sign-in task that starts only Futu OpenD. Like the existing task it is disabled unless `-Enable` is given. Updating the source registers nothing.

## 0.0.9

- `show-status.ps1 -Json` prints the same facts for other programs.
- The status shows the project's sign-in tasks, on or off, and whether anything starts each data service at sign-in.

## 0.0.8

- `show-status.ps1` now sees when IB Gateway lost its session after the login. It looks for the connection to the IBKR server and shows since when it exists. Without it, Gateway counts as missing.

## 0.0.7

- Repair: every command that reads the project's configuration failed in Windows PowerShell 5.1 when the calling shell came from PowerShell 7, for example Git Bash or an editor terminal. 5.1 then looked in the PowerShell 7 module folder first. Each command now puts its own module folder first.
- Repair: `show-status.ps1` returned 1, a data service is missing, when it broke off itself. It now returns 2, not known.

## 0.0.6

- New command `show-status.ps1`: shows whether IB Gateway and Futu OpenD run, answer on their port and are logged in, and which CN and US programs run. It only looks. See [status](operations.md#status).
- The root commands now return the exit code their implementation chose. Before, every failure came back as 1.

## 0.0.5

Brings three separate lines of work together.

- IB Gateway: the tray helper starts with Gateway and hides each live Gateway window once, after its login completes. This also covers Gateway's own daily restart. Login windows and windows the user reopens stay visible.
- PowerShell workers start without a console window, and a login worker that passes its deadline stops the rest of the sequential login run. The waiting script then reports a timeout.
- CI checks that each PowerShell host produced its own test report.
- The [release procedure](releasing.md) and the [0.0.4 notes](release-0.0.4.md) come from the 0.0.4 branch. The other text edits on that branch were left out: they were written before the current CN workspace and conflict with the guides that describe it.

## 0.0.4

Prepared on its own branch and never merged as a release. Its code change is part of 0.0.5 in a later form. See the [0.0.4 notes](release-0.0.4.md).

## 0.0.3

See the [0.0.3 release record](release-0.0.3.md).
