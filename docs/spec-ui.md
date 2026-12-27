# UI spec (first slice)

The window is the same locally signed `coral` app the listener runs in. This slice ships
the launch boundary and the Overview section; Activity, Rules, Judge, Permissions & Health
and Updates & Help follow in that order and are placeholders until they land.

## Launch route

One binary, one product. `CoralMain` (`Sources/coral/CoralMain.swift`) decides by
`LaunchRoute` (`Sources/CoralUI/LaunchRoute.swift`):

| Start | Route |
|---|---|
| Any argument (`listen`, `service`, `--reply-to`, `--help`, …) | The existing ArgumentParser commands |
| No arguments, not started by Launch Services, or not in a bundle | The existing ArgumentParser commands (bare `coral` prints help) |
| No arguments, Launch Services start of the installed bundle | The Coral window, promoted to a regular app |
| No arguments, Launch Services start of a bundle whose job names a test data folder | Refused with a CLI-only explanation; nothing starts |

Closing the window leaves the app running in the Dock; reopening brings the same window
back. Quitting ends the interface only. Neither closing, quitting, launching nor installing
changes the switch. The window never initializes from the listener, a login item or a
relay process: those starts always carry arguments.

## Data and the switch

Screens call typed operations only; no screen parses terminal output and no screen is a
second policy writer, judge path or alert finisher. Overview reads through
`LiveOverviewClient`: `CoralStatus.gather` behind `coral status --json`, plus the newest
listener decisions from `ActivityReader` (the tail of `listen-log.jsonl` and its `.1`,
newest first, notices excluded, a partial trailing line dropped and malformed complete
lines counted). Notification status is asked of the running app directly, never through a
relayed second process. Refreshes are coalesced by generation; a slow read never
overwrites a newer one.

The switch is `ListenCommand.setOn`. Off applies immediately, with no confirmation and no
requirement to hold. On asks for confirmation first, rechecks the status at submission,
and passes `clearStop: false`, so a stop that arrives after the review survives; only the
CLI `listen on` clears a stop. On stays disabled while any of these holds: the ledger is
missing or unreadable, a stop is recorded or unreadable, the press journal is damaged or
holds an unconfirmed press, the policy does not load, LuLu access is not confirmed by a
fresh listener report, the background job is not enabled, LuLu is missing, not running or
in (or unreadably in) passive mode, or the listener report is damaged, missing or stale.
Missing notifications never block acting.

## Overview

`OverviewPresentation` (`Sources/CoralUI/OverviewModel.swift`) derives everything shown
from one `CoralStatusReport`, in this order: the "Answer LuLu alerts" switch; a stopped
banner when Coral stopped itself (reason and time, and that the window never clears a
stop); one problem row per thing that needs the owner's eye, each linking to the section
that fixes it; neutral facts for the background job, the listener (with its last report
time), the judge (when an outage began, or the last answer latency in ms, or "No answer
recorded.") and the policy (with its `on_undecided`); open alerts with why each is held;
then the last five listener decisions under Recent alerts with View All opening Activity.

A missing, dead or over-120-second listener report makes live facts unknown; Overview
shows the last report time and never a green status. Stopped, pending press, unreadable
journal, locked screen, passive LuLu and invalid policy are each marked distinctly. A
judge outage names the policy in force: under `leave` alerts wait and Coral retries;
under `allow_all` undecided alerts may be allowed for the process lifetime. With the
switch off and a fresh report behind it, Overview says exactly: "Off. Coral can still
check alerts and ask the judge. It won’t press anything." With no decisions it says "No
alerts recorded yet."; damaged log lines get their own count line and valid lines stay.

Recent-alert rows announce outcome, program, destination, source, time and rule status:
`checkmark.circle` Allow, `xmark.octagon` Block, `hand.raised` Left, `minus.circle`
Closed (including closed before answer), `exclamationmark.triangle` for unconfirmed and
mismatch results, each paired with its word. A nonempty `rule_uuid` reads "Created by
Coral"; a `saved_rule_uuid` alone reads "Confirmed rule"; otherwise "No evidence of a
rule". Nothing infers a press from an intent, an applied mark or reason text.

## Acceptance cases

Launch (`LaunchRouteTests`): UI-LR-1 any argument is the command line; UI-LR-2 a bare
terminal start is the command line with or without a bundle; UI-LR-3 a no-argument
Launch Services start of the installed bundle opens the window; UI-LR-4 a test data
folder bundle is declined naming the terminal.

Overview (`OverviewModelTests`, `RecentAlertWordingTests`, `CoralStoreTests`): UI-OV-1
healthy on shows no problems and the last answer time; UI-OV-2 eligible off can turn on
and shows the off sentence; UI-OV-3 missing access blocks and links to Permissions &
Health; UI-OV-4 a stale report is unknown and blocks; UI-OV-5 a stop blocks, names its
reason and is never cleared by the window; UI-OV-6 a pending press and a damaged journal
each block; UI-OV-7 an invalid policy blocks and links to Rules; UI-OV-8 passive LuLu
blocks; UI-OV-9 no listener report blocks; UI-OV-10 a judge outage explains `leave` and
`allow_all` without blocking; UI-OV-11 recent-alert wording (verdicts, destination,
rule status, row announcement); UI-OV-12 turning on rechecks at submission and never
touches the switch while blocked, turning off writes once at once.

Recent alerts (`ActivityReaderTests`): UI-RA-1 newest first across rotation with notices
excluded; UI-RA-2 malformed lines counted, valid lines kept; UI-RA-3 a partial trailing
line dropped uncounted; UI-RA-4 missing files read as empty.
