# UI spec (first slice)

The window is the same locally signed `coral` app the listener runs in. This slice ships
the launch boundary and all six sections: Overview, Activity, Rules, Judge,
Permissions & Health and Updates & Help.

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

## Rules

Rules (`RulesView`, `RulesInspector`, `RulesModel`) is read-only in this slice: it edits
no policy file, ledger or LuLu rule. Changes stay in LuLu (LuLu > Rules > Show) and in
`coral policy` in a terminal. The Policy segment reads the policy file through the same
loader the commands use, grouped in a `List` of disclosure groups by program key and
path, never merging paths because names match: general entries under All programs,
signer-only entries under their signer, named entries under each program path they name
repeated with the same tier index, with priority allows first within a group, then blocks,
then allows, each in file order. Rows show reason, host patterns, ports and flags
(priority, any-host, expiry); the inspector adds statement paths, signer constraints,
bundle IDs and require-signer. With no policy entry selected, the inspector shows Policy
details: statement, `on_undecided`, shared hosts, about texts, cutoffs, old keys and
entry warnings, plus the decision-order link.

Owner decisions read the ledger read-only (`LedgerReader.ownerChoices`, the ledger query
without opening for writing), grouped by program, labeled owner blocks `person.fill` red
Block and owner allows `person.fill` green Allow, expired marked, shown even when LuLu
no longer holds a matching rule (the inspector says whether it still does). LuLu reads
`rules.plist` read-only through `LuLuRulesFile`, grouped by key and path with type, scope
and match in the inspector alongside disabled, temporary, expired and unknown-lifetime
states. Attribution reuses the `coralRuleIDs` query and `RulesArchive.ownerChoices`:
only an enabled, unexpired Coral rule with no unresolved lifetime is marked Created by
Coral (filterable), missing attribution data reads Unknown, and a rule links to its
recorded event in Activity by exact UUID only. One search field filters the segment by
program or endpoint. An unreadable source shows its error with Retry, never an empty
success; an empty source says which source has no entries. The inspector trails at
740 pt of detail width and sheets below it, like Activity.

## Judge

Judge (`JudgeView`, `ModelPickerView`) shows the saved primary and optional fallback, the
configured executable and timeout, and the undecided rule. Each choice opens a searchable
picker grouped by provider from `omp models --json` through the configured executable
(the same restricted environment and bounds as the gateway), with the omp role
(`@judge`), None for the fallback, and typed `provider/model` entry that trims outer
whitespace and rejects blank segments, embedded whitespace, controls and a missing
slash; choosing the other choice's model is refused in the picker. A listed model does
not prove access, and catalog failures keep the selections visible with retry. Nothing
is rewritten on load.

Choices are a draft held in the store across navigation. Apply writes only through
`JudgePolicyEdit` (model and fallback values in `[judge]`, reparsed and compared) plus
`PolicyCommand.use`, the validated replacement the CLI uses, keeping a numbered backup;
a conflict or refusal keeps the draft and says why. Revert restores the saved choices.
Before Test Question or Apply the cost notice spells out what may be sent (program name,
path tail with home shortened, signer, host or address, port, statement and matching
about text, possibly while off, possibly to a fallback) with the full-explanation link.
An outage reported by a fresh listener report explains the actual undecided policy;
neither setting is changed here.

Test Question sends the fixed doctor example (`example.com:443`, unsigned, empty
statement and about) through the same gateway with the draft selectors, the fallback
only when the primary does not answer, so the answering selector is known. It shows a
cancellable progress state, then the answering selector, fallback use and the four
scores as labeled bars, or a launch/access/timeout/invalid explanation without raw
provider output, with Retry and Setup (Permissions & Health). Results clear on draft
edits and stay separate from listener health; testing creates no decision or rule and
never presses. When the policy is missing or invalid, Judge shows the policy error with
a link to Rules and disables the model actions.

## Permissions & Health

Permissions & Health (`HealthView`, `HealthModel`) shows both macOS grants with current
states read from the typed status report: LuLu Access is granted only on a fresh listener
report, missing when it freshly says so, unknown on stale, missing or damaged reports;
notifications follow the app's own status (authorized, denied, not decided, unavailable
separately), and missing notifications never disable acting. Background-job approval
appears when the job waits for it. Buttons only open the relevant System Settings pane
(Override, Notifications, Login Items); nothing here prompts for or toggles a grant, so
the screen is safe to open any time, and it rechecks when the app becomes active again.
Steps mirror `coral permission`: turn Coral on Generally under System & App Protection
Override (never limited to LuLu only on macOS 27.3), At Any Time, Done; the Accessibility
pane note says Coral is not added there.

Diagnostics never run automatically. Run Diagnostics first explains every check and the
one live judge request (with its possible charge) and asks for confirmation; results
then show problems first as plain findings with their fix, hints marked worth knowing
(never as passes), warnings, and a problem count. Cancelling a run keeps findings
already shown, as does a failed re-run.

## Updates & Help

Updates & Help (`HelpView`, `HelpModel`) shows the running version (the one version
source), the installed bundle version and the Homebrew copy version separately, read
from this Mac only. A missing Homebrew copy reads "Homebrew copy not found."; absent
installed reads "Not found"; a real difference between the running window and an
available copy warns with both versions named. There is no update check and no polling:
the update card explains that brew updates the command alone, then `coral install` from
that command, quit first and reopen after, with the three commands copyable and a Copy
button. Guide links (backup and update, policy, setup, security, releases) open in the
browser with their addresses always shown copyable beside them, and About Coral opens
the standard About window. No shell ever runs from this screen, and installs never
happen from the UI.

## Policy editor

Edit Policy… (File menu, Judge facts card, Rules Policy segment) opens the policy file
as a plain-text draft in a sheet, loaded through the same reader `coral policy check`
uses. With no file yet the draft starts from the starter template and Apply creates it.
Check validates the exact current draft with that parser and shows its summary lines,
entry numbers and warnings; any edit clears the check. Apply first reviews the parsed
difference (judge program/model/fallback, timeout, undecided rule, statement, shared
hosts, cutoffs, entry counts) with the warning that the listener can reconsider alerts
immediately, then saves only through `PolicyCommand.use` after comparing the on-disk
bytes with the loaded ones — a file changed elsewhere is a conflict that keeps the draft
and offers Reload. After the save the file is reparsed and compared field by field with
the draft; a mismatch restores the previous bytes. The numbered backup `PolicyCommand.use`
keeps is the same one the CLI keeps. Cancel and Revert ask before discarding edits;
Escape asks too. Judge choices edited here and in the Judge screen write the same file
through the same validated path, each save keeping its backup.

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
Rules (`RulesModelTests`, `LedgerReaderTests`): UI-RU-1 policy grouping (general, signer-only,
per-program repetition with tier index, priority order, never-match paths); UI-RU-2 policy
details and facts (hosts, ports, signer, bundle IDs, expiry, statement, shared hosts, about,
cutoffs, old keys, warnings); UI-RU-3 owner labels, grouping, expiry marking and LuLu-presence
detail; UI-RU-4 LuLu grouping by key+path and attribution matrix (active Coral only, inactive
reasons, owner labels, unknown without attribution data); UI-RU-5 segment search; UI-RU-6
Activity jumps by exact UUID (recent first, empty never); UI-RU-7 read-only owner choices
through `LedgerReader` (order, expiries, missing reads empty).
Judge (`JudgeStoreTests`, `JudgeProbeTests`, `ModelCatalogTests`, `JudgePolicyEditTests`):
UI-JU-1 draft seeding, dirty tracking, revert, and test-result clearing on edits; UI-JU-2
probe primary/fallback selector reporting and failure categorization (launch, access,
timeout, invalid); UI-JU-3 catalog parsing (chat only, dedupe, sort) and restricted load;
UI-JU-4 policy patch (replace/insert/remove fallback, append table, quoted keys, refused
dotted tables, selector validation, other fields preserved); UI-JU-5 apply success reloads
saved choices and apply failure keeps the draft with its problem. Picker, outage, invalid
policy, narrow and keyboard behavior are drive-verified (see qa log).
Permissions & Health (`HealthModelTests`): UI-HE-1 permission states (fresh granted, fresh
missing with lost-since, stale/absent unknown); UI-HE-2 notification and job words for every
state; UI-HE-3 step texts mirror `coral permission` (Generally, never LuLu-only, At Any Time,
Accessibility note) and pane URLs; UI-HE-4 doctor ordering (problems first, stable) and store
retention of findings across a failed re-run. Pane-open actions, diagnostics confirmation,
narrow and keyboard behavior are drive-verified (see qa log).
Updates & Help (`HelpModelTests`): UI-UP-1 matching versions show no warning; UI-UP-2 installed
and Homebrew mismatches each warn with both versions; UI-UP-3 missing Homebrew copy reads its
own sentence without a mismatch warning, missing installed reads Not found; UI-UP-4 update
commands and explanation and the five guide links stay exact. Version states, links, About
cross-link, narrow and keyboard behavior are drive-verified (see qa log).
Policy editor (`PolicyEditorTests`): UI-PE-1 parsed diff lines for judge, undecided, statement
and entry changes, empty when parses agree; UI-PE-2 live client against temp paths (missing
loads starter, check parses, apply writes with numbered backup and reparses, invalid draft
and stale expected bytes refused with file unchanged, unparseable disk file loads its text
with the problem named); UI-PE-3 store lifecycle (load seeds, edit clears check, apply
reloads clean, failed apply keeps draft, discard restores). Editor sheet, conflict reload,
narrow and keyboard behavior are drive-verified (see qa log).
