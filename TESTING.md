# Testing the four apps

All four compile and bundle on CI (Xcode 26.6, universal arm64 + x86_64). **None has been run on a real Mac yet**, so this is the first real run.

## Install (each app)
1. Download from [Releases](https://github.com/milan458/AppStore/releases): `nightly-Harbor`, `nightly-Switchboard`, `nightly-Dogear`, `nightly-Vanish` (ignore `nightly-Smoke`, a CI test).
2. Unzip, move the `.app` to **/Applications** (launch at login misbehaves elsewhere).
3. First launch: **right-click → Open** (builds are ad-hoc signed, not notarised). Or run `xattr -dr com.apple.quarantine /Applications/<App>.app`.
4. Grant permissions from each app's welcome window.

**Permissions reset with every new build.** Each nightly has a new ad-hoc signature, so macOS may ignore an earlier grant. If an app says a permission is missing while System Settings shows it on: select the app in that list, remove it with −, then add it again.

## What each app needs
| App | Accessibility | Screen Recording | Automation | Other |
|---|---|---|---|---|
| Harbor | To sit beside the macOS Dock | Window previews | Music / Spotify (Now Playing), System Events | Calendar & Reminders |
| Switchboard | Keystrokes, Type Text, Lock | — | System Events (dark mode, Dock) | Notifications |
| Dogear | — | — | Each browser, once | Full Disk Access (Safari import only) |
| Vanish | Detecting closes | Window snapshots | — | — |

## Default shortcuts
- Harbor: ⌃⌥⌘D show/hide docks · ⌃⌥⌘P cycle profiles · ⌃⌥⌘1–9 apply Dock preset · ⌃⌥⌘0 restore original Dock
- Switchboard: ⌃⌥Space search all actions
- Dogear: ⌃⌥D save current tab · ⌃⌥B launcher
- Vanish: none (menu-bar item)

## Watch out for
- **Harbor:** applying a Dock preset restarts the macOS Dock (`killall Dock`). An "Original Dock (backup)" preset is saved on first launch; ⌃⌥⌘0 restores it.
- **Vanish:** the effect starts a frame or two after the window disappears; ⌘W uses a snapshot up to ~2 s old.
- **Dogear:** clicking "Don't Allow" on a browser prompt has to be undone in System Settings › Privacy & Security › Automation.

## Detailed checklists
- [Harbor](apps/Harbor/README.md): docks, presets, previews, 21 widgets
- [Switchboard](apps/Switchboard/README.md): 24 steps
- [Dogear](apps/Dogear/README.md): ~30 areas
- [Vanish](apps/Vanish/README.md): 17 steps

Research and feature decisions for each app are in its `SPEC.md`.

## Reporting bugs
Note the app, the macOS version, what you did and what happened. Console.app output filtered by the app name helps most.
