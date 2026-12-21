# Harbor — product spec (v1)

Harbor is a native macOS menu-bar app by Inertia Projects. It merges three ideas into one app:

1. **Extra docks**: any number of extra docks for apps, folders, files, links and widgets, on any screen edge or floating.
2. **A widget dock**: live, local widgets (clock, weather, stats, music, clipboard, shelf, Pomodoro…) that sit in those docks.
3. **macOS Dock presets**: save the real macOS Dock as named presets and switch between them instantly, by hand or automatically.

Distribution: direct download (zip/DMG), **not** the Mac App Store. No sandbox. Accessibility, Screen Recording and Automation are used where they add value, and every one is optional.

This is a clean-room product. Everything below comes from public pages (product sites, release notes, Product Hunt, Setapp listings, press reviews, docs). No competitor binaries were downloaded, decompiled or copied, and no code, icons, names or marketing copy were reused.

---

## 1. Research: the three originals

### CoolDock (cooldock.app), per its public website
- A second dock that runs beside the macOS Dock and does not replace it. It works with the Dock visible or with Dock auto-hide.
- Multi-display support, including external displays.
- Favourite apps, app folders, favourite folders, quick actions.
- Floating layouts, **multiple dock profiles**, sizes, appearance and "styling options". Wallpapers come from a partner site.
- ~40 widgets in groups:
  - *Apps/files*: Apps & Folders, Bookmarks, File Shelf, Files & Downloads, Search, App Switcher, Dropbox.
  - *Productivity*: Pomodoro, Drink Water, Calendar & Meetings, Reminders & Todos, Progress trackers, Time widgets, Notes, Mail.
  - *Mac controls*: System Stats, Quick Toggles, Audio Controls, Clipboard, Screenshots, Voice Memo, Emoji, Weather, Photos, Now Playing.
  - *Creator*: Color Picker, Converter (units and currency), calculator.
  - *Founder/dev (account-connected)*: Revenue/Stripe-style, Social followers, Website analytics, Shopify, Resend, Dub, Dodo Payments, Polar, Plausible, DataFast, GitHub, Linear, Supabase.
- Local-first and privacy-first. Permissions (Calendar, Reminders, Contacts, Photos, Microphone, Accessibility, Automation) are requested only when a feature needs them.
- Requires macOS 14 or later. Sold as a one-time licence (1-year, lifetime and "forever" tiers) and in the six-app Appit Bundle.

### ExtraDock (ExtraDock 5 on Product Hunt, plus its public v4 docs index)
- **A dock on every screen**, so apps are on the screen you're using.
- Unlimited docks on any edge. Each dock has its own apps, folders and widgets, and its own styling.
- Folder Stacks, a **Shelf** for files, **app previews on hover**, docks that follow Spaces, profiles that switch apps per task, a widget library.
- From its documentation index:
  - *Position*: floating mode, fixed mode, orientation, snap to edges, multi-monitor, reserve dock space, notch layout.
  - *Visibility*: auto-hide, collapse mode, full-screen detection, desktop-widget mode.
  - *Items*: apps, folders and files; rearranging; app actions; drag & drop onto items; running indicators; notification settings (badges); folder display.
  - *Widgets*: spacer, divider, label, URL, shortcut, Finder, folder stack, trash, shelf, clock, IP address, live dock, Space awareness, GIF, Stripe balance, app stack, system monitor, Bluetooth battery, clicker/timer/metronome.
  - *Appearance*: icon size and colour, background, border, custom icons, icon library, magnification.
  - *Automation*: hotkeys, macOS Shortcuts and Focus.
- **App previews**: hovering a running app shows a card for each window, and clicking a card focuses it. They need Screen Recording (thumbnails) and Accessibility (focus and controls). Options: current Space only, include minimized or hidden windows, filters, card size, compact list mode with an auto-compact threshold, sort order, hover delay, and minimize/maximize/close buttons.

### DockFlow (Setapp listing "Dock presets for every task", Product Hunt "DockFlow 3")
- Save any number of macOS Dock layouts as presets (coding, design, meetings…).
- Switch in one click from the menu bar or with a keyboard shortcut. The Dock rearranges immediately.
- A preset can also open apps, browser profiles and IDE projects when applied.
- Multi-monitor: pin the Dock to one screen.
- Automation through Apple Shortcuts and Focus modes.
- Works on the built-in macOS Dock and claims to need no extra permissions. Technique (public knowledge): edit `com.apple.dock` `persistent-apps`/`persistent-others`, then restart the Dock.

## 2. Competitors researched

| App | What it does well (public reviews) | What Harbor takes |
|---|---|---|
| **uBar 4** | Windows-style taskbar, window previews and grouping, per-display bars, unresponsive-app hint; praised for its customisation. Criticised for having no presets. | Per-display docks and a running-apps section. We add the presets that reviewers said uBar lacks. |
| **ActiveDock 2** | Second dock that feels native, folders and *groups*, start-menu launcher, previews, deep icon/background/theme customisation. | App Group tiles; style presets (Midnight/Frost/Ocean/Sunset); native-feeling glass background. |
| **HiDock** | Different Dock settings per display setup (laptop alone vs. external monitor), with a clear preview UI. | Automation triggers for *external display connected/disconnected*; preset-level Dock settings (size, position, auto-hide). |
| **DockDoor** (open-source, top-rated previews) | Hover previews in grid or compact-list modes; close/minimize buttons; Liquid Glass/frosted styles; folder pop-ups; hover delay; filters. | Preview card design (thumbnail, title, inline minimize/close), hover delay and size settings, folder pop-up grid. |
| **HyperDock** | Previews for the system Dock. | Confirmed the demand for previews. |
| **Dockey** | Simple GUI for hidden Dock defaults. | The "Auto-hide the macOS Dock" switch in General. |

## 3. Harbor v1 feature list

### 3.1 Docks (priorities 1–2)
- Unlimited docks. Each has a name, on/off switch, items, placement, displays, appearance and behaviour.
- **Items**: apps, folders (open as a pop-up grid stack, newest first, drag files out), files, web links, **app groups** (one tile, pop-up grid), separators, spacers, **Trash** (drop to trash, click to open), and **widgets** (compact or wide).
- **Placement**: a screen edge (bottom/top/left/right) with left/centre/right alignment, edge gap, offset along the edge, and an optional "stay clear of the macOS Dock". Or **floating** anywhere, horizontal or vertical; drag it by its rim.
- **Displays**: main display, **every display**, or chosen displays. Assignments survive reconnects through a vendor/model/serial/name ID. The dock rebuilds when displays change.
- **Spaces**: show on all Spaces, or pin to the Space where it opened.
- **Interaction**: click to launch or activate; right-click for Open/Show, Hide, Quit, Show in Finder, Remove/Keep in Dock, Make Wide, Dock Settings. Drop files on an app to open them with it, on Trash to delete, on a folder to copy, on the shelf to stash, or on the dock to add.
- **Running apps**: indicator (dot or line), and an optional section of running unpinned apps (dock-replacement mode).
- **Reorder** by dragging tiles on the dock, or between docks. Drop a tile on Trash to remove it. Reordering also works in Settings.
- **"Dock on every display" template** copies the macOS Dock's apps into a Harbor dock on every screen (ExtraDock 5's headline feature).
- **Notification badges** read from the macOS Dock through Accessibility (`AXStatusLabel`).
- **Magnification** with a smooth cosine falloff. Hover labels.
- **Auto-hide** (reveal at the screen edge), **hide in full-screen apps**, keep above windows.
- **Appearance**: icon size 24–112, spacing, padding, corner radius, Glass / Tinted / **Invisible** background, tint colour and strength, border, shadow, one-click style presets.

### 3.2 Harbor profiles (CoolDock "dock profiles", ExtraDock "profiles")
- A profile is a named set of the docks that are on. Switch from the menu bar, ⌃⌥⌘P, a URL, an automation rule, or as part of a macOS Dock preset.

### 3.3 macOS Dock presets (priority 3, DockFlow)
- A backup "Original Dock" preset is captured automatically on first launch.
- Save the current Dock as a preset, then edit it: reorder, remove, add apps, add spacers and small spacers. Optionally restore the right side (folders and stacks).
- Optional Dock settings per preset: auto-hide, icon size, magnification, position, recents.
- On apply, a preset can also open apps, set the wallpaper on every display (CoolDock-style wallpapers) and switch a Harbor profile.
- Switch from the menu bar, ⌃⌥⌘1…9, ⌃⌥⌘0 (backup), `harbor://preset?name=…` (Shortcuts and Focus automations), or rules.
- **Automation rules**: when an app launches, when an app comes to the front, when an external display connects, when the last external display disconnects, or at a time of day on chosen weekdays. Safety: never re-apply the active preset, and wait at least 5 seconds between automatic switches.

### 3.4 Window previews (priority 4)
- Hover a running app (adjustable delay) to see its windows as cards with live ScreenCaptureKit thumbnails. Windows that are minimized or on another Space show as placeholders.
- Click a card to focus that window (AX raise + unminimize + activate). Each card has minimize and close buttons.
- Options: current Space only, thumbnail width, hover delay.
- Without Screen Recording, previews fall back to a list of window titles (Accessibility).

### 3.5 Widgets (local only, by Milan's decision)
| # | Widget | v1 behaviour |
|---|---|---|
| 5 | Clipboard history | Polls the pasteboard and keeps text and file paths. Search, pin, delete. Skips password-manager and concealed types. Optional paste-on-click (Accessibility). |
| 6 | File shelf | Drop files on the tile or panel, then drag them out to any app. Open, reveal, copy path, AirDrop all, clear. |
| 7 | Pomodoro | Focus / short / long phases, configurable lengths and long-break cadence, ring UI, sound and notification, daily count, optional auto-start. |
| 8 | System stats | CPU (with a 2-minute sparkline), memory, disk, battery, network up/down, uptime. |
| 9 | Now Playing | Music and Spotify through AppleScript: title, artist, artwork, play/pause, next, previous. Never launches a player that isn't running. |
| 10 | Calendar & Reminders | EventKit: upcoming events for N days with Join links for meetings; incomplete reminders with tick-off and quick add. |
| 11 | Quick toggles | Dark Mode (System Events), Keep Awake (IOPM assertion, like caffeinate), hidden files, desktop icons, macOS Dock auto-hide, mute, plus Sleep Display and Screen Saver actions. |
| 12 | Sound | Output device picker and volume/mute (CoreAudio). |
| 13 | Notes | Multiple quick notes with auto-save. |
| 14 | Clock & world time | Local time and date, world clocks with offsets, 24h option; day/week/month/year progress widget. |
| 15 | Drink water | Daily glass goal, progress ring, optional reminder notifications. |
| 16 | Color picker | NSColorSampler on screen; HEX/RGB/HSL copy; history. |
| 17 | Unit converter | Length, mass, temperature, volume, speed, area, data, time (Foundation `Measurement`). |
| 18 | Emoji picker | Searchable by Unicode name, with categories and recents; click to copy. |
| 19 | Recent downloads | Newest files in ~/Downloads; open, reveal, drag out. |
| 20 | Search | Spotlight (NSMetadataQuery) for apps and files by name. |
| 21 | Weather | Open-Meteo (keyless): city search, current conditions, hourly and 5-day forecast, °C/°F. |

## 4. UI/UX decisions and where each comes from
- **Menu-bar app with no Dock icon** (all three originals). The status menu toggles docks, profiles and presets and saves the current Dock (DockFlow's menu-bar switching).
- **Settings window in the System Settings style**: sidebar plus grouped forms (ActiveDock 2 and modern macOS). A dock list on the left and an editor with *Items / Position / Appearance / Behavior* tabs (ExtraDock's management window).
- **Glass background with subtle border and shadow** by default, plus an Invisible mode (ExtraDock invisible mode, DockDoor frosted style).
- **Widget tiles**: rounded "squircle" tiles with colour-coded category gradients, compact or wide. A click opens a native popover with the full widget (CoolDock-style live widgets).
- **Preview cards**: thumbnail, title and inline minimize/close (DockDoor and ExtraDock previews).
- **Folder pop-up grid**, newest first, with drag-out (ExtraDock Folder Stacks, DockDoor folder pop).
- **Onboarding**: one window that lists each permission with why it's needed, live status and Allow/Open Settings buttons, plus a launch-at-login switch (ExtraDock permission prompts, CoolDock's ask-only-when-needed stance).
- **Safety first for the real Dock**: automatic backup preset and rate-limited automatic switching (my own decision, because a restart loop of the Dock would be terrible).

## 5. v1 scope vs later
**In v1:** everything in section 3.

**Later (not in v1):**
- Account-connected widgets (Stripe/revenue, Shopify, GitHub, Linear, Plausible, analytics, Supabase, Dropbox, Mail). Milan scoped v1 to local widgets only.
- Currency conversion (needs a rates API), screenshots, voice memo, photos, bookmarks, Bluetooth battery, IP address, GIF, Tamagotchi-style pet, metronome.
- Custom icons and an icon library, notch layout, collapse mode, desktop-widget mode, reserve dock space (would need private APIs or resizing other windows).
- Per-window app filters for previews, compact list mode, sort order.
- Import/export of dock configs (JSON is already in Application Support, so this is easy to add).
- Focus-mode triggers without Shortcuts (no public API; v1 uses Shortcuts → `harbor://` URLs).
- Sparkle auto-updates, Developer ID signing and notarisation, DMG packaging (CI currently ships an ad-hoc signed zip).

## 6. Architecture
- SwiftPM executable target, SwiftUI + AppKit, no dependencies. macOS 14+.
- `HarborStore` holds a single `HarborState` (docks, profiles, presets, rules, settings, widget settings) saved as debounced JSON at `~/Library/Application Support/com.inertiaprojects.harbor/state.json`. Widget data has its own files: `clipboard.json`, `notes.json`, `shelf.json`, `water.json`, `pomodoro.json`, `colors.json`. Decoding is tolerant, so files from older builds still load.
- `DockManager` diffs (dock × screen) and keeps one `DockController` per pair. Each controller owns a non-activating borderless `NSPanel` hosting `DockRootView`. Geometry (`DockMetrics`) is computed deterministically, so hover hit-testing, popover anchors and magnification never depend on SwiftUI layout feedback. A 30 Hz pointer poll drives hover, magnification, auto-hide and previews. Panels ignore mouse events outside the visible band, so the transparent headroom never blocks clicks.
- `WindowPreviewController` (ScreenCaptureKit + AX), `BadgeService` (Dock AX tree), `SystemDock`/`PresetManager` (CFPreferences on `com.apple.dock` + `killall Dock`), `AutomationEngine`, `HotkeyCenter` (Carbon hot keys, no permission needed), `PermissionCenter`, `LoginItem` (SMAppService).
