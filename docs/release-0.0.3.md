# Release 0.0.3

Version 0.0.3 introduced IBKR session preservation and recording checks for the maintenance group. The published source dates to November 7, 2026. [Published source](https://github.com/victor000000/autorestart_tws_gateway_futu_opend/commit/ff868fb49587e17f6d73992c3418244a4fdbe9bb)

## Changes in this version

- Starting TWS with IBKR Desktop running, or starting Desktop with TWS or Gateway running, reports the conflict before launching the new client. Existing clients keep their sessions. An already-running target can be reused.
- In 0.0.3 the maintenance group starts Futu OpenD, IB Gateway and OBS. A recording failure can fail the group wait after the two API services are ready. Check the group definitions in the installed revision when operating a later release.
- The OBS starter checks for a recording-start marker, an output path and any later recording failure. On reuse it reads the newest OBS log. Check OBS itself when log evidence is stale or incomplete.
- The offline wrapper fixtures add the executable extension they need to their own test environment. Synthetic starter tests cover client reuse and conflicts before launch.

## Operator impact

Choose the IBKR client needed for the session before requesting a new launch. TWS and Gateway can still contend for the same brokerage login. After a partial group failure, inspect each worker before authorizing another action. A ready local listener indicates that the expected service accepted a connection. Account identity and upstream connectivity still need verification in the client.

Use the current checkout’s guides for commands and source recovery. [Operations](operations.md) · [Release procedure](releasing.md)
