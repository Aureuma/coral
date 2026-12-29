# Changelog

## [v0.7.0] - 2026-12-29

### Added

- Added double-clicking a row in Activity to open its details, as pressing Return already did: inline beside the list on a wide window, and as a sheet on a narrow one.

### Changed

- Started the Coral window on the last section you used when the start-on-last-section setting was on. With it off, or with an unknown saved section, the window started on Overview as before.

### Fixed

- Fixed the judge gateway's idle watch churning for as long as a judge session lived: a cancelled idle sleep no longer re-armed the watch and cancelled the sleeper that replaced it, so the listener no longer kept growing toward the watchdog's memory limit while idle.

## [v0.6.0] - 2026-12-28

### Changed

- Coral now always decided an alert that neither your policy nor the judge settled clearly, instead of leaving it open for you. An unsure judge answer leaned allow or block by its scores, with a tie counted as block, and the press lasted for the life of the program.
- Allowed an alert when the judge could not answer at all, whether it failed, timed out or gave unusable scores. The outage was still reported, and the Allow lasted for the life of the program.
- Allowed the judge's own program and a bare address on a port with no name to judge, without asking the judge, each for the life of the program. Several names for one address were judged under either setting as well.
- Kept both `on_undecided` words, `"leave"` and `"allow_all"`, working in existing policies. Both now decided the same way under the never-leave rule, and `coral status`, `coral doctor` and the policy check said so where they named the setting.

## [v0.5.0] - 2026-12-28

### Added

- Added the Coral window in the same app: open Coral from Finder or the Dock for the switch, what needs your eye, recent decisions and the listener, judge and policy state. Closing it or quitting leaves Coral switched exactly as it was.
- Added Activity: recent alerts and saved decisions in two timelines, with filters and an inspector showing the reason, the saved-rule evidence and the judge scores. It reads only. Recording or undoing your own decision stays `coral allow`, `coral block` and `coral undo`.
- Added Rules: your policy, your recorded decisions and LuLu's saved rules side by side, including which rules Coral's own presses made and how long each will last. The window changes none of them.
- Added the Judge screen: the saved primary and fallback models, the judge program and timeout, a model picker and a test question through the same path the listener uses. Apply saves through the same checked policy replacement as the command line, with a numbered backup.
- Added Permissions & Health and Updates & Help. The first shows the LuLu access and notification states and opens the matching settings pane. The second shows the running, installed and Homebrew versions and the update commands, and checks nothing online.
- Added a plain-text policy editor in the window, with the policy checked before it is saved, a guard against overwriting changes made elsewhere, and the numbered backup kept.

### Changed

- The app is named Coral in every layout. Its bundle name and display name are Coral whatever the bundle folder is called.

## [v0.4.0] - 2026-12-28

### Added

- Added a listener that reads LuLu's connection alerts, verifies the asking program, presses Allow or Block and checks the rule LuLu saved. A new installation starts switched off.
- Added a policy file for your own allows and blocks, with an AI judge for what the policy does not decide. Unclear cases stay open for you by default.
- Added commands to grant the permission, check the installation, see recent decisions, record your own, test the policy and read LuLu's rules.
- Added installation from source through Homebrew. `coral install` signs the app on your Mac with your certificate, and after `brew upgrade coral` it updates the app under the same signing team.
- Added an app icon.
- `coral install` put the app in `/Applications`, and moved an app that an earlier build had left in `~/Applications`.
- Added guides for setup, the policy, updating and removal, and a skill file for AI agents that operate Coral.

### Changed

- `coral listen on` now says what would keep Coral from answering, and points to `coral doctor` for the full check.
- The judge follows the timeout in your policy, counted from when a request is sent. Requests queued behind others are still sent and answered.
- The judge asks the model you have set in omp, or the chat model your policy names, and asks the optional second model (`fallback_model`) once inside the same wait only when the first answer fails outright.
- Judge, saved-score and fallback decisions now press a rule for the process lifetime instead of a 23-hour or 1-hour expiry. Policy and owner decisions keep their own durations.

### Fixed

- `coral install` refuses a second install while one is already running, refuses a backup that is not a signed Coral app, notices a dangling link at the app path before changing anything, and puts the old app back if registering the new background job fails. With `--no-link`, the `coral` link is left alone.
- `coral status` and `coral doctor` say each fact once. A missing LuLu permission shows when it was lost only after a real loss, and old policy keys are reported as a hint, not a problem.
- The judge-outage notice is sent only while Coral is switched on.
- The listener no longer retained LuLu's rules file on every read: a busy listener read it about fifty times per press and grew until the watchdog ended it. Coral now reads it in chunks.

### Security

- Coral asked macOS for access to LuLu only, pressed nothing for a program it could not verify, and stopped itself when a saved rule did not match the press.
