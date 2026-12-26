# Testing the four apps

All four are at **v1.1.0** and compile and bundle on CI (Xcode 26.6, universal arm64 + x86_64). **None has been run on a real Mac yet**, so this is the first real run.

## Install (each app)
1. Download from [Releases](https://github.com/milan458/AppStore/releases): `nightly-Harbor`, `nightly-Switchboard`, `nightly-Dogear`, `nightly-Vanish` (ignore `nightly-Smoke`, a CI test).
2. Unzip, move the `.app` to **/Applications** (launch at login misbehaves elsewhere).
3. First launch: **right-click → Open** (builds are ad-hoc signed, not notarised). Or run `xattr -dr com.apple.quarantine /Applications/<App>.app`.
4. Grant permissions from each app's welcome window.

**Permissions reset with every new build.** Each nightly has a new ad-hoc signature, so macOS may ignore an earlier grant. If an app says a permission is missing while System Settings shows it on: select the app in that list, remove it with −, then add it again.

## What each app needs
| App | Accessibility | Screen Recording | Automation | Other |
|---|---|---|---|---|
| Harbor | To sit beside the macOS Dock; focusing windows from previews | Window previews | Music / Spotify (Now Playing), System Events | Calendar & Reminders, Microphone (Voice Memo), Desktop folder (Screenshots) |
| Switchboard | Keystrokes, Type Text, Lock, New Window / Close All, double-tap triggers | — | System Events (dark mode, Dock) | Notifications; Input Monitoring may be needed for double-tap triggers |
| Dogear | — | — | Each browser, once | Full Disk Access (Safari import only); Notifications (page changes, weekly reminder) |
| Vanish | Detecting closes | Window snapshots | — | — |

## Default shortcuts
- Harbor: ⌃⌥⌘D show/hide docks · ⌃⌥⌘P cycle profiles · ⌃⌥⌘1–9 apply Dock preset · ⌃⌥⌘0 restore original Dock
- Switchboard: ⌃⌥Space search all actions · ⌃⌥K keyboard navigation of the bar
- Dogear: ⌃⌥D save current tab · ⌃⌥B launcher · in the app: ⇧⌘S save tabs as a session · ⌥⌘L listen
- Vanish: none (menu-bar item)

## Watch out for
- **Harbor:** applying a Dock preset restarts the macOS Dock (`killall Dock`). An "Original Dock (backup)" preset is saved on first launch; ⌃⌥⌘0 restores it, and the menu bar has "Undo Last Dock Switch" (last 10 Docks are kept).
- **Vanish:** the effect starts a frame or two after the window disappears. If the GPU Disintegrate looks wrong, turn off Settings › General › "Use the GPU". "Precise ⌘W snapshots" is experimental and off by default.
- **Dogear (now called Savelark):** clicking "Don't Allow" on a browser prompt has to be undone in System Settings › Privacy & Security › Automation. The first v1.1 launch keeps `library-v1-backup.json`; v1 and v1.1 Macs can share a sync folder.
- **Dogear 1.2 and 1.3** (test build `nightly-Dogear--features`): the first launch keeps `library-v1.1-backup.json`; v1.1 and v1.2 Macs can share a sync folder. "Save to Dogear" in the Share menu may have to be turned on under System Settings › General › Login Items & Extensions. "Close These Tabs…" really closes browser tabs: try it with tabs you don't need.
- **Dogear browser extensions** (1.3): Chrome: Settings › Capture › Browser extension › Save Extension Folder…, load it at `chrome://extensions` (Developer mode › Load unpacked), then turn on "Connect Google Chrome". Safari: turn on Develop › Developer Settings… › Allow unsigned extensions (again after each Safari restart), then enable "Dogear for Safari" in Safari's settings. Step-by-step in Dogear's README.
- **Switchboard:** the first v1.1 launch keeps `config-v1-backup.json`.

## Detailed checklists
- [Harbor](apps/Harbor/README.md): docks, presets, previews, 21 widgets
- [Switchboard](apps/Switchboard/README.md): 24 steps
- [Dogear](apps/Dogear/README.md): ~30 areas, plus the v1.2 (12 areas) and v1.3 (browser extensions) checklists
- [Vanish](apps/Vanish/README.md): 17 steps

Research and feature decisions for each app are in its `SPEC.md`.

## Reporting bugs
Note the app, the macOS version, what you did and what happened. Console.app output filtered by the app name helps most.
