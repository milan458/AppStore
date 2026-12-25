# Inertia Projects — Mac apps monorepo

Four direct-download (non-App-Store) macOS utilities, built clean-room from public information about the AppitStudio bundle and its competitors. Never copy another app's code, binaries, icons, names or marketing text.

| Dir | Product | Inspired by |
|---|---|---|
| `apps/Harbor` | **LagoonDock** (called Harbor up to 1.8; the folder, branches and Swift module keep that name). Extra docks, widget dock, dock presets | CoolDock + ExtraDock + DockFlow |
| `apps/Switchboard` | Menu-bar action launcher | ExtraBar |
| `apps/Dogear` | Bookmark manager with sync | Shiori |
| `apps/Vanish` | Window-close animations | Kapoof Pro |

## Build system (no Xcode project)
- Each app is a SwiftPM package: `apps/<App>/Package.swift`, sources in `Sources/<App>/`, bundle metadata in `Support/Info.plist` (+ optional `Support/<App>.entitlements`, `Support/AppIcon.icns`).
- `scripts/bundle-app.sh <App>` wraps the release binary into an ad-hoc signed `.app` in `dist/`.
- Swift 6 toolchain (CI: Xcode 26.6, macOS 26.5 SDK), `swift-tools-version:5.10` (Swift 5 language mode to avoid strict-concurrency noise). Deployment target macOS 14 unless the app says otherwise; gate newer APIs with `if #available(macOS 26, *)`.
- SwiftUI + AppKit. No third-party dependencies unless essential (prefer none — CI has no cache).
- Persistence: JSON in `~/Library/Application Support/<bundle id>/` via Codable, or SwiftData if truly needed.
- Bundle IDs: `com.inertiaprojects.<app lowercase>` (Harbor: `com.inertiaprojects.lagoondock`).
- Signed builds: pushing `app/<App>--signed` runs `signed.yml` (Developer ID, notarized DMG as a run artifact, nothing published). LagoonDock's downloads go in the public repo `milan458/lagoondock-releases`.

## CI loop (this workspace is Linux: you cannot compile Swift for macOS locally)
1. Work on branch `app/<App>` (e.g. `app/Harbor`). Push with `git -c push.negotiate=true push origin app/<App>`.
2. GitHub Actions (macos-latest) builds only that app and writes `results/<App>.md` to the `ci-results` branch, with the commit SHA, every `error:`/`warning:` line and the log tail.
3. Read it: `git fetch --depth 1 origin ci-results && git show origin/ci-results:results/<App>.md`. Check that the `commit:` line matches your pushed SHA; a build takes about 3–8 minutes, so `sleep 240` and re-fetch until it does.
4. Fix and repeat until PASSED. A passing build is published as GitHub prerelease `nightly-<App>` with `<Name>.zip` (Harbor: `LagoonDock.zip`).
- Push small, compile-checked increments rather than one giant push. Keep code you can't compile simple and conventional: compile errors are the main risk.
- `ci-results` is force-updated: fetch it with `git fetch origin '+refs/heads/ci-results:refs/remotes/origin/ci-results'`. A newer push cancels the running build, which then shows as FAILED with a cut-off log.
- Top-level code in `main.swift` must be wrapped in `MainActor.assumeIsolated` in Swift 5 mode.
- `gh` GraphQL commands (e.g. `gh release view`) are blocked here; use `gh api`.
- Testing guide for humans: `TESTING.md`.
- Parallel feature branches: `app/<App>--<topic>` (e.g. `app/Harbor--widgets`) build only that app and report to `results/<App>--<topic>.md`, publishing prerelease `nightly-<App>--<topic>`.
- Harbor visual check: put `[snapshots]` in a commit message on an `app/Harbor*` branch. CI then renders every tile and popover, the gallery and Settings in all themes, light and dark, and publishes prerelease `snapshots-<branch suffix>` with `snapshots.zip`. Look at the images after any theme, tile or icon change. Add `[looks]` beside `[snapshots]` to draw only the looks (every widget on each of the 10 looks, and live docks): quicker. A full run is three jobs side by side (looks, live, panels); each must print `snapshot-part done`, or the job fails.
- Harbor colours: a dock's `DockTone` (`Core/Tones.swift`) sets text, accent, type, surface and glow together, and `ToneColors` keeps them readable. Widget drawings are data in `Widgets/Icons/WidgetArtData.swift`, one shape per line.
