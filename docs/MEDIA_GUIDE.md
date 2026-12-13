# SightHook Media Guide

This guide produces the real screenshots and 12-second demo that replace the honest placeholder cards in the repository. The README must never ship a broken image; placeholders stay in place until each real asset is captured.

## Deliverables

| Asset | Path | Target |
|---|---|---|
| Hero demo GIF | `docs/assets/demo.gif` | 1080 px wide, 15 fps, palette-optimized, under ~10 MB |
| Hero demo video | `docs/assets/demo.mp4` | 1080 px wide, H.264, `yuv420p`, `+faststart`, no audio |
| Region overlay | `docs/assets/screenshot-overlay.png` | 1600×1000 px, dark mode |
| Menu bar popover | `docs/assets/screenshot-menubar.png` | 1600×1000 px, dark mode |
| Watcher inspector | `docs/assets/screenshot-inspector.png` | 1600×1000 px, dark mode |
| Notification/action log | `docs/assets/screenshot-notification.png` | 1600×1000 px, dark mode |
| Social preview | `docs/assets/social-preview.png` | 1280×640 px, already generated |

The existing `demo-placeholder.png` and four `screenshot-*.png` files are clearly labeled placeholders. The README references those exact real filenames, so overwriting them with real captures updates the README automatically.

## Preflight

1. Grant **Screen Recording** and **Notifications** to SightHook.
2. Grant Screen Recording to Terminal if you plan to use `screencapture`.
3. Use a clean desktop: neutral wallpaper, no confidential windows, no unrelated menu bar glyphs.
4. Quit non-essential menu bar apps. Keep the clock and SightHook visible.
5. Set the display to **1920×1080 or larger** at the default Retina scaled resolution. A 2560×1440 desktop gives the cleanest 16:9 recording.
6. Set System Settings → Appearance to **Dark** and turn on Reduce transparency only if the UI needs more contrast.
7. Disable Slack, Mail, and calendar notification banners except for SightHook.
8. Use two watchers in the popover: one active, one paused or warning-state, so status dots and thumbnails read clearly.
9. Prepare a watcher named **Terminal build** with the **Terminal — Build Finished / Error** preset and a helpfully visible Shell action, for example:

   ```zsh
   printf 'build hook: %s\n' "$SIGHTHOOK_MATCH"
   ```

10. Set the Terminal window to roughly **960×540 points** and the cover window to **1080×680 points**. The inspector is **1080×720 points**.

## Recording setup

Use QuickTime through **⌘⇧5**:

1. Choose **Record Selected Portion**.
2. Draw a 16:9 region around the menu bar, Terminal, popover, and inspector area. On a 1920×1080 display, a **1600×900 pt** region is ideal.
3. Set **Options → Microphone: None**.
4. Set **Options → Show Mouse Clicks** if you want visible clicks.
5. Save to `~/Desktop/sighthook-demo.mov`.
6. Record at 30 fps if available. The optimization script converts the GIF to 15 fps and the MP4 to 30 fps.

On a laptop display smaller than 1920×1080, record the full screen and crop to 16:9 before running the optimizer. The MP4/GIF only need to be 1080 px wide after encoding.

## 12-second storyboard

Prepare the Terminal with a neutral prompt and the watcher already configured. Start recording, then follow this timeline:

| Time | Action | What the viewer sees |
|---|---|---|
| 0.0–2.0s | Click the SightHook menu bar icon. | Live watcher rows, status dots, app icons, thumbnails, and OCR snippets. |
| 2.0–4.5s | Press **⇧⌘O**. Hover the Terminal, then drag a crop around the build output. Keep the drag visible briefly. | Dimmed overlay, cyan/indigo window outline, app/title badge, HUD, and live pixel dimensions. Release to create the selection. |
| 4.5–5.5s | The inspector opens on the new/updated watcher. Show the live crop and the **Build Finished** rule. | Preview, monospaced OCR, diff pane, and live rule badge. |
| 5.5–7.0s | Switch to the cover window, then run the prepared Terminal build command. | The Terminal is now occluded. The watcher continues reading in the background. |
| 7.0–9.0s | Let the text change to `BUILD SUCCEEDED`. | The menu bar icon switches to the triggered state and the macOS notification banner appears. |
| 9.0–11.0s | Click the notification or menu bar item and open the Events tab. | Trigger timestamp, matched text, shell exit code, stdout, and notification outcome. |
| 11.0–12.0s | End recording on the inspector event log. | A clean final frame that reads as a working product, not a mockup. |

### Prepared Terminal demo command

Run this from a clean Terminal prompt. It waits long enough for you to cover the Terminal:

```zsh
sleep 3
clear
printf 'BUILD SUCCEEDED\n'
printf 'Queue position: 3\n'
```

Type the command but do not press Return until the cover window is ready. Press Return, immediately bring the cover window forward, and wait for the watcher to poll.

For a more theatrical build, run:

```zsh
for i in 1 2 3; do
  clear
  printf 'Building… %s/3\n' "$i"
  sleep 1
done
clear
printf 'BUILD SUCCEEDED\n'
printf 'Queue position: 3\n'
```

## Screenshot checklist

Capture real UI, not mockups. Use dark mode and a clean desktop.

### Overlay

- Start region selection and begin a drag over a Terminal window.
- Hold the drag and capture after a delay:

  ```bash
  screencapture -x -T 5 docs/assets/screenshot-overlay.png
  ```

- Then press **⇧⌘O** and begin the drag within five seconds.
- The frame must show the dimmed background, crisp window outline, app/title badge, mode HUD, and pixel-dimension pill.
- Crop the result to 1600×1000 with Preview if necessary.

### Menu bar popover

- Open the popover, then use a delayed full-screen capture:

  ```bash
  screencapture -x -T 3 docs/assets/screenshot-menubar.png
  ```

- Open the popover within three seconds.
- Show two watchers, distinct status dots, app icons, thumbnails, and clean OCR snippets.
- Crop to 1600×1000.

### Inspector

- Open the inspector on a watcher with captured text and at least one history entry.
- Show the Preview tab: live crop, OCR text, inline diff, and history chips.
- Capture the window with **⌘⇧4 → Space** or use `screencapture` and crop.
- Save as `docs/assets/screenshot-inspector.png` at 1600×1000.

### Notification and event log

- Trigger a watcher while the inspector is visible.
- Capture the notification banner and the Events tab with shell/webhook outcomes expanded.
- The action log should show a real exit code, stdout/stderr, or HTTP status.
- Save as `docs/assets/screenshot-notification.png` at 1600×1000.

### File-size discipline

- Screenshots: under about 1.5 MB each. Resize with:

  ```bash
  sips --resampleWidth 1600 docs/assets/screenshot-overlay.png
  ```

- Optional lossless compression: `pngquant` or ImageOptim, if installed.
- Remove personal data from every frame before saving.

## Encoding the demo

Run the media pipeline:

```bash
Scripts/optimize-media.sh ~/Desktop/sighthook-demo.mov
```

The script checks for `ffmpeg`, generates a palette-optimized 15 fps GIF at 1080 px wide, and creates an H.264 MP4 with `yuv420p`, `+faststart`, and no audio.

If `ffmpeg` is missing:

```bash
brew install ffmpeg
```

## Replacing the README demo

The README already references `docs/assets/demo-placeholder.png` so it renders on day one. After encoding the real demo, replace the demo block with:

```html
<p align="center">
  <img src="docs/assets/demo.gif" width="100%" alt="SightHook demo">
</p>
```

For the GitHub-hosted MP4, drag `docs/assets/demo.mp4` into the GitHub README editor (or upload it to the release/attachment editor) and paste the generated `user-attachments` URL into the marker comment. GitHub does not play a raw relative repository MP4 inline.

Keep the GIF as the broad-compatibility fallback and link the MP4 for viewers who want a crisp version.

## Replacing the screenshot placeholders

Overwrite these files with real captures:

- `docs/assets/screenshot-overlay.png`
- `docs/assets/screenshot-menubar.png`
- `docs/assets/screenshot-inspector.png`
- `docs/assets/screenshot-notification.png`

The README picks them up automatically. The optional placeholder SVGs can stay or be replaced; the README uses the PNGs.

`Scripts/generate-assets.swift` regenerates app icons, menu bar icons, the logo, and the social card. By default it skips existing demo/screenshot placeholder files so it cannot overwrite real captures; run it with `--force` only when you intentionally want to reset the placeholders.

## Social preview

The repository social card is generated at `docs/assets/social-preview.png` (1280×640). Upload it in **GitHub → Settings → Social preview**. Re-run the asset generator only if branding changes, then upload the new file.

## Final checklist

- [ ] Real overlay screenshot captured at 1600×1000.
- [ ] Real menu bar screenshot captured at 1600×1000.
- [ ] Real inspector screenshot captured at 1600×1000.
- [ ] Real notification/action-log screenshot captured at 1600×1000.
- [ ] 12-second demo recorded without personal data.
- [ ] `docs/assets/demo.gif` generated at 1080 px, 15 fps, palette-optimized.
- [ ] `docs/assets/demo.mp4` generated with H.264, `yuv420p`, `+faststart`.
- [ ] README demo block swapped to the real GIF or MP4 attachment.
- [ ] No local README image paths are broken.
- [ ] File sizes are GitHub-friendly.
