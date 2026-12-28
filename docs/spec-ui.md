# UI spec (first slice)

The window is the same locally signed `coral` app the listener runs in. This slice ships
the launch boundary, the Overview section and Activity; Rules, Judge, Permissions & Health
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

## Activity

Activity (`ActivityView`, `DecisionInspector`, `ActivityModel`) keeps the two timelines
separate with a segmented picker and separate counts ("N events · M saved decisions").
Recent alerts read every `listen-log.jsonl` and `.1` line through `ActivityReader.all`,
newest first, notices excluded; damaged complete lines are counted and reported while
valid lines stay, and a partial trailing line waits uncounted. Saved decisions read
`coral.db` read-only through `LedgerReader` (no creation, migration or permission
change), ordered by decided time then id descending like `coral log`; stored `ask`
reads as Left and legacy `failure` as Fallback. The inspector lists an entry's
`history` in insertion order like `coral log ID`; a history row is a state change,
not necessarily a new alert.

Every row shows verdict symbol and word (`checkmark.circle` Allow, `xmark.octagon`
Block, `hand.raised` Left, `minus.circle` Closed, `exclamationmark.triangle` for
unconfirmed and mismatch), program, host:port, source (Policy, Judge, Owner rule,
Fallback, Listener, Program ended), local time and rule status. Program/path and host
texts and the verdict and source menus combine with AND over the whole segment; each
segment offers only its own verdicts and sources, defaults are All, Clear Filters
resets, and any change resets paging to 100 rows a page. Rows announce outcome,
program, destination, source, time and rule status to VoiceOver. Return or double-click
opens the details; Escape dismisses the sheet and keeps the selection, which refresh
preserves by stable id.

Layout follows the measured detail-pane width, never the window: at 740 pt and above
the 300 pt inspector trails, below it opens as a sheet; beside a trailing inspector the
table is six columns at 760 pt of list and otherwise reflows to verdict, program and
destination with source, time and rule on the destination's second line, filters stacked
in two whole rows. No essential field hides and hosts never break mid-token.

The inspector shows reason, path, destination, signer where recorded, duration,
expiry, timings and, when recorded, the four judge scores as labeled bars (Telemetry,
Forbidden by policy, Expected for this program, Known host); a judge source without
scores says "Not recorded.", like every other missing value. Rule evidence never
overclaims: a nonempty `rule_uuid` reads "Created by Coral", a `saved_rule_uuid` alone
"Confirmed rule"; on saved rows only an id recorded as Coral's own reads as created,
a recorded id in the current LuLu rules reads as confirmed, a recorded id missing
there as "Absent now", unreadable evidence as "Unknown" and no recorded id as "No
evidence of a rule", with `applied` shown separately from the verdict. Segments link
by `ledger_id` only when present. "No matching decisions" with Clear Filters stays
separate from empty timelines and from damaged sources, which keep their valid lines
beside a retry.

Overview's missing LuLu access is a dedicated banner (not only a problem row): the
fresh-report `missing` word shows its own card with the fix and a button to
Permissions & Health, and blocks turning on.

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
Activity (`ActivityViewTests`): UI-ACT-1 verdict words, symbols, groups and sources for
every outcome; UI-ACT-2 combined program, host, verdict and source filters with AND and
per-segment choices; UI-ACT-3 paging by 100 with range text, page clamping and page
lookup by row; UI-ACT-4 separate recent and saved rows, stored ask as Left, applied
apart from the verdict; UI-ACT-5 rule evidence (created, confirmed, absent now,
unknown, none; empty ids absent); UI-ACT-6 detail-pane layout thresholds; UI-ACT-7
score wording and clamping; UI-ACT-8 store activity refresh and history load, failure
and forced retry; UI-ACT-9 identical twin lines stay separately selectable and a
selection restores by stable id. UI-OV-3 also covers the dedicated missing-access
banner text. The read-only ledger itself is covered by `LedgerReaderTests` (UI-LR-5:
ordered entries and history, missing reads empty without creating, damaged throws,
reads change nothing, pre-`coral_rules` ledgers still read).
