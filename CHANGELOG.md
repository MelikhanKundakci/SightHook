# Changelog

All notable changes to SightHook are documented in this file. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and the project adheres to [Semantic Versioning](https://semver.org/).

## [Unreleased]

## [0.1.0] - 2026-12-12

Initial public release. A privacy-first macOS menu bar app that watches regions of specific windows and reacts to on-device OCR text.

### Core

- Swift 6 `SightHookCore` library with normalized coordinate geometry, a pixel-diff pre-filter, trigger-rule evaluation, frontmost-window alert suppression, capture/OCR/action protocols, and a headless test suite (239 unit tests).
- ScreenCaptureKit window-locked capture using `desktopIndependentWindow`, so occluded, unfocused, moved, and resized windows keep updating.
- Shadow-free exact Retina sizing, own-window and overlay exclusion, fixed-display-region fallback, and automatic window re-attachment by bundle ID and title.
- Warning and recovery states for minimized, hidden, off-space, Stage Manager, and closed windows.
- Deterministic Vision OCR off the main actor with accurate/fast modes, automatic language detection, language correction, optional high-contrast grayscale preprocessing, bounding boxes, and stable top-to-bottom line ordering.

### Rules and watchers

- Five trigger types: **Any Text Change** (whitespace-insensitive with a change threshold), **Contains / Does Not Contain**, **Regex Match** (with `$1`, `$2`, … capture groups), **Numeric Threshold** (US/EU number formats), and **No Text Change / Stall Detection**.
- Five built-in developer presets: **Terminal — Build Finished / Error**, **Download — 100%**, **Queue — Position Below 10**, **Any Text Change**, and **Build / Stream Stalled (60s)**.
- `ANY` / `ALL` multi-rule matching, stability debounce across `N` consecutive polls (1–20), cooldown, and one-shot auto-pause.
- **Snooze** for 15m / 30m / 1h with a live countdown badge, a native **"Snooze 15m"** notification action, and persisted state across relaunches.
- Duplicate, JSON import/export, per-watcher polling interval, and high-contrast OCR toggle.

### Actions

- Concurrent action dispatch for notifications, system sounds, shell commands, and HTTP webhooks, preserving action order and isolating per-action failures.
- Guarded native notifications with click-to-activate target apps, and a curated system-sound catalog with preview.
- Safe shell execution as `/bin/zsh -c` with an enriched `PATH`, environment-only dynamic data (including `SIGHTHOOK_MATCH_1`, `SIGHTHOOK_MATCH_2`, … capture groups), concurrent pipe draining, and process-group timeout escalation from `SIGTERM` to `SIGKILL`.
- Validated HTTP(S) webhooks with ISO-8601 JSON, 1-click payload presets for **Generic JSON**, **Discord**, **Slack**, and **ntfy**, custom headers, timeouts, and truncated response logging with HTTP status.

### Inspector and automation

- Watcher inspector with side-by-side live crop and OCR previews, toggleable OCR bounding boxes, and inline **Adjust Crop** drag handles and coarse/fine nudge controls.
- Inline added/removed diff highlighting and a rolling 20-entry OCR history with snapshot replay.
- **Test Actions** dry-run that executes every enabled action against the latest text without touching cooldown or trigger history, plus expandable event logs for stdout, stderr, exit codes, timeouts, and HTTP statuses.
- `sighthook://` URL scheme for `new`, `inspector`, `pause-all`, `resume-all`, `pause/<name>`, `resume/<name>`, `snooze/<name>?minutes=`, `check/<name>`, and `test-actions/<name>`.

### App and system integration

- Native AppKit menu bar shell with `NSStatusItem` / `NSPopover`, dynamic template status icons, SwiftUI watcher rows, and Screen Recording permission onboarding.
- Multi-display region-selection overlay with live window highlighting, app/title badges, a 4× magnifier loupe, a live dimension pill, and Window-Locked / Fixed Screen Region modes.
- Settings with a Carbon `RegisterEventHotKey` recorder, persisted polling and OCR defaults, notification permission controls, and Launch at Login via `SMAppService`.
- Versioned atomic JSON persistence at `~/Library/Application Support/SightHook/watchers.json` with corrupt-file backup recovery and backward-compatible decoding.

### Tooling and documentation

- Programmatic branding pipeline for the AppIcon set, menu bar template icons, repository logo, and social preview card.
- Universal `arm64` + `x86_64` release tooling, Developer ID signing and notarization support, Homebrew Cask generation, GitHub Actions CI/release workflows, and media optimization.
- Full documentation set covering privacy, honest limitations, building from source, and TCC-stable local signing.

[Unreleased]: https://github.com/MelikhanKundakci/SightHook/compare/v0.1.0...HEAD
[0.1.0]: https://github.com/MelikhanKundakci/SightHook/releases/tag/v0.1.0
