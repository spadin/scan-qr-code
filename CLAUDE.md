# CLAUDE.md

Guidance for working in this repo. Read alongside `README.md` (user-facing) and
`docs/app-store-listing.md` (store copy/answers).

## What this is

A native macOS **menu bar agent app** that detects QR/Aztec/DataMatrix/PDF417
codes on screen via Apple Vision and copies them to the clipboard. SwiftPM
package; the `.app` bundle is assembled by a script (no `.xcodeproj`).
Re-architected to be **Mac App Store eligible** (sandboxed, in-process capture).

## Commands

```bash
swift build && swift test          # compile + tests (6 tests, keep green)
./scripts/build-app.sh --run       # assemble build/ScanQRCode.app and (re)launch
./scripts/build-app.sh --debug     # faster debug build
./scripts/uninstall.sh [--purge]   # clean slate (TCC + container + prefs)
./scripts/make-icon.sh             # regenerate Resources/AppIcon.icns
./scripts/make-screenshot.sh       # regenerate the App Store screenshot
fastlane certs|package|upload|release   # MAS release (needs paid program + ASC key)
```

## Architecture

`Sources/ScanQRCode/Contracts.swift` is the frozen seam. The pipeline:
`ScanEngine.performScan` → `ScreenCapturing` (async, returns `CGImage`) →
`QRDetecting` → clipboard + `ScanFeedback`. `AppDelegate` injects the concrete
implementations. Capture/detection never touch the main actor work; feedback
does. Don't widen the seam casually — it's deliberately small.

## Non-obvious constraints (don't regress these)

- **Sandbox-safe only.** No shelling out, no temp files, no extra entitlements.
  Capture is `SCScreenshotManager` (ScreenCaptureKit). Reintroducing
  `Process`/`screencapture`/disk I/O breaks App Store eligibility.
- **macOS 14+** minimum (SCScreenshotManager). Keep `Package.swift` and the
  Info.plist `LSMinimumSystemVersion` in sync.
- **Signing → TCC persistence.** Screen Recording permission is keyed to the
  code signature; ad-hoc changes every build. `build-app.sh` auto-detects a
  stable identity (override `CODESIGN_IDENTITY`, `-` = ad-hoc). Always signs
  with `ScanQRCode.entitlements` (App Sandbox).
- **HUD rounding** uses `NSVisualEffectView.maskImage`, not
  `layer.cornerRadius` — a behind-window material ignores layer masking;
  `invalidateShadow()` makes the shadow follow it. See `HUDFeedback.swift`.
- **Hotkeys + menu**: `MenuBarController` is `NSMenuDelegate` and calls
  `KeyboardShortcuts.disable/enable` in `menuWillOpen/menuDidClose` — required,
  or buffered key events fire on menu close.
- **URL auto-open** is intentionally restricted to `http`/`https` (no
  `mailto:`/`tel:`/custom schemes from a scanned code) — see `ScanEngine`.
- **Coordinates**: `ScreenCapture` converts the overlay's global bottom-left
  rect to display-local top-left points for `SCStreamConfiguration.sourceRect`.
  Selection overlays every active display and captures from the display where
  the drag began.

## Naming (do not change)

- Public / store / `CFBundleDisplayName`: **"Scan Screen QR Code"**.
- Bundle ID: **`com.sandropadin.ScanQRCode`** — registered, app record tied to
  it. Never change.
- Internal `CFBundleName` / target / executable / Xcode scheme: `ScanQRCode`.
- The assembled `.app` **bundle filename** is `Scan Screen QR Code.app` — this
  is what Finder / the Applications folder display (macOS shows the bundle
  filename, not `CFBundleDisplayName`). The executable inside stays `ScanQRCode`.
  `build-app.sh` / `package-mas.sh` keep these as `APP_DISPLAY_NAME` vs
  `APP_NAME`; the `.pkg` stays `ScanQRCode.pkg`.

## Conventions

- Match the existing concise doc-comment style; no ceremony.
- Not on a feature-branch workflow; commit to the working branch. Commit
  messages end with a `Co-Authored-By: Claude <model>` trailer naming the
  model that wrote them (history mixes versions, e.g. Opus 4.7 / 4.8).
- After UI/string/behavior changes, rebuild via `build-app.sh --run` and keep
  `swift test` green.

## Status

**Live on the Mac App Store** — v1.0 / build 5 (app id 6770797205,
https://apps.apple.com/app/id6770797205). Build 4 was rejected twice under
Guideline 2.1(a) — the second rejection ("failed to launch any main window or
menu bar extra") was a discoverability issue, not a crash: a pure menu bar
agent shows no UI on launch, so the reviewer never found the status item.
Fixed by the welcome/how-to window (`WelcomeWindow.swift`) that auto-shows on
launch independent of the status item; build 5 cleared review.

Version 1.0.1 / build 6 is prepared as the multi-monitor bug-fix release. Run
`fastlane release`, push metadata with `fastlane deliver_metadata`, bind the
processed build to version 1.0.1, then submit. See the project memory
(`app-store-submission-status`) and `docs/releasing.md` for the full cert,
validation, Fastlane, and App Store Connect pipeline. Version defaults live in
`release.env`; update them and the release notes together for each release.
