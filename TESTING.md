# Testing the four apps

Harbor, Dogear and Vanish are described here at **v1.1.0**, Switchboard at **v1.2.0** (branch build `nightly-Switchboard--features`). All compile and bundle on CI (Xcode 26.6, universal arm64 + x86_64). **None has been run on a real Mac yet**, so this is the first real run.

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
| Switchboard | Keystrokes, Type Text, Lock, New Window / Close All, double-tap triggers, window layouts, AI text | Only for the Designer pack's screen captures | System Events (dark mode, Dock) | Notifications; Input Monitoring may be needed for double-tap triggers; Calendars (next meeting); Location (only for triggers that name a Wi-Fi network) |
| Dogear | — | — | Each browser, once | Full Disk Access (Safari import only) |
| Vanish | Detecting closes | Window snapshots | — | — |

## Default shortcuts
- Harbor: ⌃⌥⌘D show/hide docks · ⌃⌥⌘P cycle profiles · ⌃⌥⌘1–9 apply Dock preset · ⌃⌥⌘0 restore original Dock
- Switchboard: ⌃⌥Space search all actions · ⌃⌥K keyboard navigation of the bar
- Dogear: ⌃⌥D save current tab · ⌃⌥B launcher
- Vanish: none (menu-bar item)

## Watch out for
- **Harbor:** applying a Dock preset restarts the macOS Dock (`killall Dock`). An "Original Dock (backup)" preset is saved on first launch; ⌃⌥⌘0 restores it, and the menu bar has "Undo Last Dock Switch" (last 10 Docks are kept).
- **Vanish:** the effect starts a frame or two after the window disappears. If the GPU Disintegrate looks wrong, turn off Settings › General › "Use the GPU". "Precise ⌘W snapshots" is experimental and off by default.
- **Dogear:** clicking "Don't Allow" on a browser prompt has to be undone in System Settings › Privacy & Security › Automation. The first v1.1 launch keeps `library-v1-backup.json`; v1 and v1.1 Macs can share a sync folder.
- **Switchboard:** the first v1.2 launch keeps `config-v2-backup.json` (v1.1 kept `config-v1-backup.json`). Everything new is off until you turn it on. AI text and “Describe It” need macOS 26 with Apple Intelligence. Opening Dogear collections needs Dogear 1.2 or later (test build `nightly-Dogear--features`). CI starts the app and checks start-up, migration, the assistant server, file triggers, clipboard rules, receiving a sync, restoring a window and replacing selected text; the rest is untried on a real Mac.

## Detailed checklists
- [Harbor](apps/Harbor/README.md): docks, presets, previews, 21 widgets
- [Switchboard](apps/Switchboard/README.md): 88 steps (59–88 are new in v1.2)
- [Dogear](apps/Dogear/README.md): ~30 areas
- [Vanish](apps/Vanish/README.md): 17 steps

Research and feature decisions for each app are in its `SPEC.md`.

## Reporting bugs
Note the app, the macOS version, what you did and what happened. Console.app output filtered by the app name helps most.
