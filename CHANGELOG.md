# Changelog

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
