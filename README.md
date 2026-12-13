<p align="center">
  <img src="docs/assets/logo.png" width="112" alt="SightHook app icon">
</p>

<h1 align="center">SightHook</h1>

<p align="center">
  <strong>Watch any window. React to any text.</strong><br/>
  A native, privacy-first macOS menu bar app that watches regions of specific windows and fires notifications, sounds, shell hooks, or webhooks the moment on-device OCR text matches.
</p>

<p align="center">
  <a href="#installation"><img alt="macOS 14+" src="https://img.shields.io/badge/macOS-14%2B-111111?style=flat-square&logo=apple&logoColor=white"></a>
  <img alt="Swift 6" src="https://img.shields.io/badge/Swift-6.0-F05138?style=flat-square&logo=swift&logoColor=white">
  <img alt="Universal Binary" src="https://img.shields.io/badge/Universal-arm64%20%7C%20x86__64-5CE7F2?style=flat-square">
  <img alt="100% on-device OCR" src="https://img.shields.io/badge/OCR-100%25%20on--device-5CE7F2?style=flat-square">
</p>

<p align="center">
  <a href="https://github.com/MelikhanKundakci/SightHook/releases/latest"><img alt="Latest release" src="https://img.shields.io/github/v/release/MelikhanKundakci/SightHook?style=flat-square&label=release&color=5CE7F2"></a>
  <a href="https://github.com/MelikhanKundakci/homebrew-tap"><img alt="Homebrew Cask" src="https://img.shields.io/badge/Homebrew-cask-FBB040?style=flat-square&logo=homebrew&logoColor=white"></a>
  <a href="LICENSE"><img alt="MPL-2.0" src="https://img.shields.io/badge/License-MPL--2.0-5CE7F2?style=flat-square"></a>
</p>

## The demo

<p align="center">
  <img src="docs/assets/demo.gif" width="100%" alt="SightHook animated demo">
</p>

<p align="center"><sub><strong>Window-locked selection with a 4× magnifier loupe → the watched window is covered by another window → SightHook keeps reading it and fires an instant background notification, shell hook, and Discord webhook.</strong> Prefer video? <a href="docs/assets/demo.mp4">Open the full-resolution demo.mp4</a>.</sub></p>

## Why SightHook?

- **Background occluded-window tracking.** Window-locked capture uses ScreenCaptureKit's `desktopIndependentWindow` filter, so a watched region keeps updating while its window is covered, moved, or unfocused.
- **100% on-device Vision OCR.** Text recognition runs locally through Apple's Vision framework. No cloud OCR, no analytics, no account.
- **Near-zero idle CPU.** Every crop is compared against the last OCR baseline before Vision runs. Static regions cost almost nothing; only meaningful pixel changes invoke OCR.
- **100% native, zero dependencies.** AppKit menu bar shell, SwiftUI inspector, AppKit selection panels, Carbon hotkeys, and a protocol-driven Swift core. No Electron, no web runtime, no third-party SPM packages.

## Screenshots

<table>
  <tr>
    <td width="50%" valign="top">
      <img src="docs/assets/screenshot-overlay.png" width="100%" alt="Window-locked region selection with magnifier loupe">
      <br/>
      <strong>Window-locked selection &amp; 4× loupe</strong><br/>
      <sub>A live magnifier loupe and dimension pill track every drag, with live window highlighting, app/title badges, and Window-Locked / Fixed Screen Region modes.</sub>
    </td>
    <td width="50%" valign="top">
      <img src="docs/assets/screenshot-menubar.png" width="100%" alt="SightHook menu bar popover with snooze countdowns">
      <br/>
      <strong>Menu bar popover with snooze countdowns</strong><br/>
      <sub>Status dots, owning app icons, cropped thumbnails, OCR snippets, and live <em>Snoozed 14:59</em> countdowns — all in a compact 360 pt layout.</sub>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <img src="docs/assets/screenshot-inspector.png" width="100%" alt="SightHook watcher inspector with OCR boxes and crop adjustment">
      <br/>
      <strong>Inspector with OCR boxes &amp; crop adjustment</strong><br/>
      <sub>Side-by-side live crop preview with toggleable OCR bounding boxes, drag-handle or nudge <em>Adjust Crop</em> controls, inline diffs, and rolling OCR history.</sub>
    </td>
    <td width="50%" valign="top">
      <img src="docs/assets/screenshot-notification.png" width="100%" alt="SightHook trigger notification and expandable event log">
      <br/>
      <strong>Test Actions &amp; expandable event logs</strong><br/>
      <sub>Dry-run every enabled action from the inspector, then inspect expandable outcomes with stdout/stderr, exit codes, timeouts, and HTTP statuses.</sub>
    </td>
  </tr>
</table>

## Rule engine & presets

Mix and match five trigger types, then decide how they combine.

| Trigger type | What it does |
|---|---|
| **Any Text Change** | Fires when OCR output changes, with whitespace-insensitive matching and a minimum change-threshold control. |
| **Contains / Does Not Contain** | Substring matching with case-sensitive and ignore-whitespace toggles. |
| **Regex Match** | Full regular expressions with `$1`, `$2`, … capture groups exposed to every action. |
| **Numeric Threshold** | `>`, `>=`, `<`, `<=`, `==`, `!=` comparisons that understand US and EU number formats (`1,234.56` and `1.234,56`), with an optional capture pattern. |
| **No Text Change (Stall Detection)** | Fires when the recognized output freezes for X seconds — perfect for hung builds, stalled streams, and dead progress bars. |

**5 built-in developer presets:**

- **Terminal — Build Finished / Error**
- **Download — 100%**
- **Queue — Position Below 10**
- **Any Text Change**
- **Build / Stream Stalled (60s)**

**Trigger behavior:**

- **ANY / ALL matching** across every enabled rule.
- **Stability debounce** requiring `N` consecutive polls (1–20) before firing.
- **Cooldown** measured from the last trigger, plus **one-shot auto-pause** for fire-once watchers.
- **Frontmost mute** for window-locked watchers: while the watched window itself is frontmost, notifications, sounds, shell hooks, and webhooks are skipped — and the change you are already viewing is not replayed when you switch away. Toggle **Mute while target window is frontmost** per watcher.
- **Snooze** for `15m`, `30m`, or `1h`, with a persisted countdown badge and a native **"Snooze 15m"** button right on macOS notifications.

## Inspector power tools

- **Side-by-side live preview** of the current crop and recognized text.
- **Toggleable OCR bounding boxes** drawn over recognized lines.
- **Inline Adjust Crop** with drag handles and coarse (2%) / fine (0.5%) nudge controls — no fullscreen re-selection needed.
- **Inline diff highlighting** of added and removed text.
- **Rolling 20-entry OCR history** with one-click replay of any snapshot.
- **Per-watcher polling interval** and **high-contrast OCR** preprocessing toggle.
- **"Test Actions" dry-run** that runs every enabled action against the latest text without touching cooldown or trigger history.
- **Duplicate**, **JSON Import**, and **JSON Export** for fast watcher iteration and backups.

## Actions & real-world recipes

Four action types run concurrently when a watcher fires: **Notification**, **System Sound**, **Shell Command**, and **HTTP Webhook**. One failing action never blocks the others.

### Native webhooks with 1-click presets

The Webhook action ships with payload formatters, so Discord, Slack, and ntfy work without shell workarounds:

| Preset | Request it sends |
|---|---|
| **Generic JSON** | `POST` `application/json` with the full camelCase payload (including `captures`). |
| **Discord** | `POST` `{"content": "**Watcher**\nmatched text"}`, truncated to Discord's 2,000-character limit. |
| **Slack** | `POST` `{"text": "*Watcher*: matched text"}` for incoming webhooks. |
| **ntfy** | `POST` `text/plain` with the matched text as the body and a `Title` header. |

Add **Custom HTTP Headers** such as `Authorization: Bearer …` or `X-Api-Key` for authenticated endpoints. `Content-Type` is set automatically but can be overridden.

#### Generic JSON payload

```json
{
  "watcherName": "Terminal build",
  "appName": "Terminal",
  "windowTitle": "build — zsh",
  "text": "BUILD SUCCEEDED",
  "previousText": "Building…",
  "match": "BUILD SUCCEEDED",
  "captures": [],
  "timestamp": "2026-12-12T22:13:20Z"
}
```

#### Discord — queue alert

Set **Payload Format** to **Discord** and paste your `https://discord.com/api/webhooks/...` URL. No `jq`, no shell command.

#### Slack — deploy finished

Set **Payload Format** to **Slack** and paste your incoming webhook URL.

#### ntfy — background job

Set **Payload Format** to **ntfy** and use a topic URL such as `https://ntfy.sh/your-private-topic`.

#### Shell hook — Terminal build completion → sound and local log

```zsh
mkdir -p "$HOME/Library/Logs"
printf '%s\t%s\t%s\n' \
  "$SIGHTHOOK_TIMESTAMP" \
  "$SIGHTHOOK_APP_NAME" \
  "$SIGHTHOOK_MATCH" \
  >> "$HOME/Library/Logs/SightHook-events.log"

if [[ "$SIGHTHOOK_TEXT" == *"BUILD FAILED"* ]]; then
  say "Build failed"
else
  say "Build finished"
fi
```

Rule preset: **Terminal — Build Finished / Error**. Use a 30-second cooldown.

Regex capture groups are available as numbered environment variables, so a rule like `Build #(\d+) (succeeded|failed)` can drive:

```zsh
say "Build $SIGHTHOOK_MATCH_1: $SIGHTHOOK_MATCH_2"
```

### Safe shell hooks

Shell commands run as `/bin/zsh -c` with an enriched `PATH`, OCR data passed **only** through environment variables — never interpolated into the command string, so quoting and command substitution stay safe. Timeouts run from 1 to 600 seconds and escalate from `SIGTERM` to `SIGKILL` across the whole process group.

| Variable | Value |
|---|---|
| `SIGHTHOOK_WATCHER_NAME` | Watcher name |
| `SIGHTHOOK_APP_NAME` | Owning app or fixed-region display |
| `SIGHTHOOK_WINDOW_TITLE` | Target window title |
| `SIGHTHOOK_TEXT` | Current OCR text |
| `SIGHTHOOK_PREV_TEXT` | Previous OCR text |
| `SIGHTHOOK_MATCH` | Matched text or regex match |
| `SIGHTHOOK_MATCH_1`, `SIGHTHOOK_MATCH_2`, … | Regex capture groups (`$1`, `$2`, …) |
| `SIGHTHOOK_TIMESTAMP` | ISO-8601 trigger time |

### URL scheme automation (`sighthook://`)

Drive SightHook from Raycast, Alfred, Apple Shortcuts, Stream Deck, or terminal scripts:

```bash
open "sighthook://new"                              # start a new window-locked selection
open "sighthook://inspector?watcher=Build"          # open a watcher in the inspector
open "sighthook://pause-all"
open "sighthook://resume-all"
open "sighthook://pause/Build"
open "sighthook://resume/Build"
open "sighthook://snooze/Build?minutes=15"
open "sighthook://check/Build"                      # force an immediate capture + evaluation
open "sighthook://test-actions/Build"               # dry-run every enabled action
```

The watcher query accepts a UUID, an exact name (case-insensitive), or a unique name substring. `minutes` ranges from `1` to `1440` and defaults to `15`.

## Installation

### Homebrew

```bash
brew tap MelikhanKundakci/tap
brew install --cask sighthook
```

### Direct download

Download `SightHook-<version>-universal.zip` from [GitHub Releases](https://github.com/MelikhanKundakci/SightHook/releases/latest), move `SightHook.app` to `/Applications`, and launch it.

If a release was built without Developer ID notarization, clear the quarantine attribute once:

```bash
xattr -cr /Applications/SightHook.app
```

**Requirements:** macOS 14 Sonoma or newer. SightHook is a menu bar app (`LSUIElement`), so it appears in the menu bar rather than the Dock.

## Quick start

1. Launch SightHook and open the menu bar popover.
2. Grant **Screen Recording** access from the amber banner, then click **Recheck**.
3. Press **⇧⌘O** (or click **New**) to enter region-selection mode.
4. Drag over a region inside a window. Use **Tab** (or click the HUD) to switch to **Fixed Screen Region** mode. Press **Esc** or right-click to cancel.
5. Configure rules and actions in the inspector. A new watcher starts with a text-change rule and a notification action so it is immediately useful.
6. Press **Force Check** — or run `open "sighthook://check/<name>"` — to capture and test the current rules instantly.

## Privacy & honest limitations

SightHook is built around a simple rule: **screenshot content never leaves your Mac unless you explicitly configure a shell hook or webhook.** Vision OCR runs through Apple's local Vision framework. Watcher configuration is stored in `~/Library/Application Support/SightHook/watchers.json`; screen crops and OCR history remain in memory and are not persisted by default.

| Scenario | What works | Honest limit |
|---|---|---|
| Occluded or unfocused window | Window-locked capture continues via ScreenCaptureKit | The window must still exist and be on-screen |
| Window moved or resized | Normalized crop follows the window | OCR may briefly lag a very fast resize |
| Minimized window | Amber warning state and automatic re-attach attempt | macOS does not render minimized windows for capture |
| Hidden app or Stage Manager | Amber warning with recovery by bundle ID + title | Restore the app/window before capture resumes |
| Window on another Space | Re-attaches when it returns | Off-space windows are not visible to the compositor |
| Inactive browser tab | Active tab content is captured | Browsers do not render inactive tabs |
| Closed window | Warning + automatic title/bundle re-attach | Content cannot be read until a matching window returns |
| DRM / secure video | Some frames may be blank | Protected content can be excluded by macOS |
| Faint or tiny UI text | High-contrast grayscale preprocessing option | Use a tight crop and accurate OCR for best results |
| Screen Recording permission | Banner, System Settings button, recheck | SightHook cannot read windows without TCC approval |

Shell hooks execute with your user privileges, exactly as configured. Review commands before enabling them. Webhook destinations are contacted only when a watcher fires. There is no telemetry, no crash reporter, no account, and no auto-update mechanism.

## Architecture

SightHook is split into a headless core library and a native app shell.

```text
ScreenCaptureKit ──▶ normalized crop ──▶ pixel-diff pre-filter
                                              │
                          unchanged ──────────┴──▶ skip Vision
                                              │
                              changed ────────┴──▶ Vision OCR
                                                       │
                                                       ▼
                                        rules + debounce + cooldown
                                                       │
                                                       ▼
                                 notifications · sounds · shell · webhooks
```

- **`SightHookCore`** — domain models, coordinate normalization, window discovery/re-attachment, ScreenCaptureKit capture, Vision OCR, pixel-diff pre-filter, all five trigger types (including stall detection), regex capture groups, numeric parsing, ANY/ALL evaluation, debounce/cooldown/one-shot/snooze state, concurrent action dispatch, webhook payload presets, `sighthook://` command parsing, and versioned JSON persistence.
- **`SightHookApp`** — AppKit `NSStatusItem` + `NSPopover`, multi-display selection panels with a 4× loupe, SwiftUI inspector with OCR boxes and crop adjustment, permission onboarding, notification handling (including the native **Snooze 15m** action), URL-scheme routing, and Carbon global hotkeys.
- **Protocols around every system boundary** keep the core test suite headless. The **239 headless unit tests** in `SightHookCoreTests` never need Screen Recording permission, notifications, an `.app` bundle, or network access.

Key locations:

- [`Sources/SightHookCore`](Sources/SightHookCore) — headless engine
- [`Sources/SightHookApp`](Sources/SightHookApp) — native UI
- [`Tests/SightHookCoreTests`](Tests/SightHookCoreTests) — 239 unit tests
- [`Scripts/generate-assets.swift`](Scripts/generate-assets.swift) — deterministic branding pipeline

## Building from source

**Prerequisites:** macOS 14+, Xcode 16+ with Swift 6, and XcodeGen.

```bash
brew install xcodegen
xcodegen generate

xcodebuild build \
  -scheme SightHook \
  -destination 'platform=macOS' \
  CODE_SIGNING_ALLOWED=NO

xcodebuild test \
  -scheme SightHookCoreTests \
  -destination 'platform=macOS' \
  CODE_SIGNING_ALLOWED=NO
```

Build a universal release locally:

```bash
Scripts/build-release.sh 0.1.0 --dry-run
```

The release script builds `arm64` + `x86_64`, verifies both slices with `lipo`, ad-hoc signs or uses Developer ID credentials from the environment, optionally notarizes, and writes `dist/SightHook-0.1.0-universal.zip` plus `checksums.txt`.

### Keep Screen Recording permission across rebuilds

macOS ties Screen Recording TCC approval to the app's code identity. Ad-hoc signatures change every build, which can make macOS reset the permission during development.

Create a stable local self-signed **Code Signing** certificate in Keychain Access (Certificate Assistant → Create a Certificate), trust it, then sign local builds with it:

```bash
xcodebuild build \
  -scheme SightHook \
  -destination 'platform=macOS' \
  CODE_SIGN_STYLE=Manual \
  CODE_SIGN_IDENTITY="SightHook Dev" \
  DEVELOPMENT_TEAM=""
```

Choose the same identity in Xcode's Signing & Capabilities panel if you build from the IDE. A stable signature dramatically reduces TCC resets.

### Regenerate visual assets

```bash
swift Scripts/generate-assets.swift
```

This deterministically renders the macOS AppIcon set, four menu bar template icon states, `docs/assets/logo.png`, and `docs/assets/social-preview.png`.

### Optimize recorded media

```bash
Scripts/optimize-media.sh ~/Desktop/sighthook-demo.mov
```

Produces palette-optimized `docs/assets/demo.gif` (15 fps, 1080 px wide) and H.264 `docs/assets/demo.mp4` (`yuv420p`, `+faststart`, no audio).

## Contributing

Issues and pull requests are welcome. Please run the core test suite before opening a PR:

```bash
xcodegen generate
xcodebuild test -scheme SightHookCoreTests -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO
```

Keep system-facing behavior behind protocols in `SightHookCore` and add headless tests for new rules, capture geometry, storage, URL commands, or action behavior.

## License

SightHook is available under the [Mozilla Public License 2.0](LICENSE).

<p align="center"><sub>Built with Swift, ScreenCaptureKit, Vision, AppKit, SwiftUI, and Carbon. No cloud. No Electron.</sub></p>
