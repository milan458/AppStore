# LagoonDock — product spec (v1, v1.1)

LagoonDock is a native macOS menu-bar app by Inertia Projects. It merges three ideas into one app:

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

| App | What it does well (public reviews) | What LagoonDock takes |
|---|---|---|
| **uBar 4** | Windows-style taskbar, window previews and grouping, per-display bars, unresponsive-app hint; praised for its customisation. Criticised for having no presets. | Per-display docks and a running-apps section. We add the presets that reviewers said uBar lacks. |
| **ActiveDock 2** | Second dock that feels native, folders and *groups*, start-menu launcher, previews, deep icon/background/theme customisation. | App Group tiles; style presets (Midnight/Frost/Ocean/Sunset); native-feeling glass background. |
| **HiDock** | Different Dock settings per display setup (laptop alone vs. external monitor), with a clear preview UI. | Automation triggers for *external display connected/disconnected*; preset-level Dock settings (size, position, auto-hide). |
| **DockDoor** (open-source, top-rated previews) | Hover previews in grid or compact-list modes; close/minimize buttons; Liquid Glass/frosted styles; folder pop-ups; hover delay; filters. | Preview card design (thumbnail, title, inline minimize/close), hover delay and size settings, folder pop-up grid. |
| **HyperDock** | Previews for the system Dock. | Confirmed the demand for previews. |
| **Dockey** | Simple GUI for hidden Dock defaults. | The "Auto-hide the macOS Dock" switch in General. |

## 3. LagoonDock v1 feature list

### 3.1 Docks (priorities 1–2)
- Unlimited docks. Each has a name, on/off switch, items, placement, displays, appearance and behaviour.
- **Items**: apps, folders (open as a pop-up grid stack, newest first, drag files out), files, web links, **app groups** (one tile, pop-up grid), separators, spacers, **Trash** (drop to trash, click to open), and **widgets** (compact or wide).
- **Placement**: a screen edge (bottom/top/left/right) with left/centre/right alignment, edge gap, offset along the edge, and an optional "stay clear of the macOS Dock". Or **floating** anywhere, horizontal or vertical; drag it by its rim.
- **Displays**: main display, **every display**, or chosen displays. Assignments survive reconnects through a vendor/model/serial/name ID. The dock rebuilds when displays change.
- **Spaces**: show on all Spaces, or pin to the Space where it opened.
- **Interaction**: click to launch or activate; right-click for Open/Show, Hide, Quit, Show in Finder, Remove/Keep in Dock, Make Wide, Dock Settings. Drop files on an app to open them with it, on Trash to delete, on a folder to copy, on the shelf to stash, or on the dock to add.
- **Running apps**: indicator (dot or line), and an optional section of running unpinned apps (dock-replacement mode).
- **Reorder** by dragging tiles on the dock, or between docks. Drop a tile on Trash to remove it. Reordering also works in Settings.
- **"Dock on every display" template** copies the macOS Dock's apps into a LagoonDock dock on every screen (ExtraDock 5's headline feature).
- **Notification badges** read from the macOS Dock through Accessibility (`AXStatusLabel`).
- **Magnification** with a smooth cosine falloff. Hover labels.
- **Auto-hide** (reveal at the screen edge), **hide in full-screen apps**, keep above windows.
- **Appearance**: icon size 24–112, spacing, padding, corner radius, Glass / Tinted / **Invisible** background, tint colour and strength, border, shadow, one-click style presets.

### 3.2 LagoonDock profiles (CoolDock "dock profiles", ExtraDock "profiles")
- A profile is a named set of the docks that are on. Switch from the menu bar, ⌃⌥⌘P, a URL, an automation rule, or as part of a macOS Dock preset.

### 3.3 macOS Dock presets (priority 3, DockFlow)
- A backup "Original Dock" preset is captured automatically on first launch.
- Save the current Dock as a preset, then edit it: reorder, remove, add apps, add spacers and small spacers. Optionally restore the right side (folders and stacks).
- Optional Dock settings per preset: auto-hide, icon size, magnification, position, recents.
- On apply, a preset can also open apps, set the wallpaper on every display (CoolDock-style wallpapers) and switch a LagoonDock profile.
- Switch from the menu bar, ⌃⌥⌘1…9, ⌃⌥⌘0 (backup), `lagoondock://preset?name=…` (Shortcuts and Focus automations), or rules.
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
- Focus-mode triggers without Shortcuts (no public API; v1 uses Shortcuts → `lagoondock://` URLs).
- Sparkle auto-updates, Developer ID signing and notarisation, DMG packaging (CI currently ships an ad-hoc signed zip).

## 6. Architecture
- SwiftPM executable target, SwiftUI + AppKit, no dependencies. macOS 14+.
- `HarborStore` holds a single `HarborState` (docks, profiles, presets, rules, settings, widget settings) saved as debounced JSON at `~/Library/Application Support/com.inertiaprojects.lagoondock/state.json`. Widget data has its own files: `clipboard.json`, `notes.json`, `shelf.json`, `water.json`, `pomodoro.json`, `colors.json`. Decoding is tolerant, so files from older builds still load.
- `DockManager` diffs (dock × screen) and keeps one `DockController` per pair. Each controller owns a non-activating borderless `NSPanel` hosting `DockRootView`. Geometry (`DockMetrics`) is computed deterministically, so hover hit-testing, popover anchors and magnification never depend on SwiftUI layout feedback. A 30 Hz pointer poll drives hover, magnification, auto-hide and previews. Panels ignore mouse events outside the visible band, so the transparent headroom never blocks clicks.
- `WindowPreviewController` (ScreenCaptureKit + AX), `BadgeService` (Dock AX tree), `SystemDock`/`PresetManager` (CFPreferences on `com.apple.dock` + `killall Dock`), `AutomationEngine`, `HotkeyCenter` (Carbon hot keys, no permission needed), `PermissionCenter`, `LoginItem` (SMAppService).

---

## 7. v1.1 (version 1.1.0, build 2)

v1 was built without running on a Mac, so v1.1 starts with a robustness pass. Everything new is additive: new settings decode with defaults, so v1 `state.json` files load unchanged, and the defaults keep v1 behaviour.

### 7.1 Robustness fixes
| Area | Problem in v1 | v1.1 fix |
|---|---|---|
| Preset apply | An empty or broken preset could wipe the Dock; missing apps became "?" tiles; nothing was verified before `killall Dock`. | Missing apps are skipped. A preset whose apps are all missing is refused. An empty preset is never applied automatically, and a manual apply asks first. After writing, LagoonDock checks that `CFPreferencesAppSynchronize` succeeded and reads `persistent-apps` back. If either check fails, it does not restart the Dock. |
| Dock restarts | Rapid applies (hotkeys, URLs, rules, the auto-hide toggle) each ran `killall Dock`. | Restarts are coalesced: at most one every 1.5 s, and the latest request wins. |
| Undo | No way back except the first-launch backup. | Before every switch, LagoonDock saves the current Dock to `dock-backups/` and keeps the newest 10. **Undo Last Dock Switch** is in the menu bar and in Presets (↶). Each undo walks one step further back. |
| Window focus from previews | Title matching beat frame matching, so the wrong window could win. With no match, a random window was raised. `openApplication` sent a "reopen" event, which can create new windows. | Frame distance decides and title breaks ties. If nothing is close (for example, the window is on another Space), LagoonDock activates the app instead of raising the wrong window. The app is brought forward with AX `kAXFrontmost` (cooperative activation ignores `activate()` from background apps), then the window is raised and focused, with a fallback 0.2 s later. |
| Menus and docks | While a tile's context menu was open, the auto-hide dock faded away and window previews could pop up over the menu. | LagoonDock tracks top-level menus (`NSMenu.didBeginTracking`). While a menu is open, docks don't hide or collapse and previews close. |
| Previews while clicking or dragging | Previews could open while a mouse button was held, for example while dragging a tile. | Previews open only when no mouse button is down. |
| Preview hover corridor | Moving slowly from the icon up to the previews crossed the label headroom and closed them. | The area between the tile and the preview panel counts as inside. |
| Automation permission pill | It showed "Not asked yet" whenever System Events wasn't running. | `procNotFound` keeps the last known state. |

### 7.2 New widgets (25 widget types in total)
| Widget | Behaviour | Idea from |
|---|---|---|
| **Screenshots** | Follows `com.apple.screencapture location` (default: Desktop). On the Desktop it shows only real captures (`kMDItemIsScreenCapture`, plus localised file-name prefixes); a dedicated folder shows all images and movies. Thumbnail grid: click opens Quick Look (arrow keys browse), double-click opens the file, drag out to any app. The context menu has Copy Image, Copy Path, Show in Finder, Add to Shelf and Trash. A camera button opens the Screenshot app. | CoolDock "Screenshots" widget; the CleanShot X / Dropover style of quick access to recent captures |
| **Voice Memo** | AVAudioRecorder (AAC m4a, mono) saves to `~/Music/Harbor Memos`. A big record button with a live level ring and timer; the tile shows a pulsing red dot while recording. The list has play/stop with progress, rename, show in Finder, Add to Shelf, trash and drag out. Microphone access is asked on first record and is listed in Permissions. | CoolDock "Voice Memo"; Apple Voice Memos' one-button flow |
| **Bookmarks** | Read-only view of **Dogear**. It reads `~/Library/Application Support/com.inertiaprojects.dogear/library.json`. If that file is missing, it merges the `library-<deviceID>.json` files in Dogear's sync folder (Dogear's `sync.folder` preference, else `iCloud Drive/Dogear`), with the newest edit winning. Shows Pinned and Recent (by last opened, else created), plus search. Click a bookmark to open it; Copy Link and Copy as Markdown are in the context menu. With no Dogear library, it shows an explanation instead. | CoolDock "Bookmarks"; Raycast/Alfred-style quick open |
| **Currency** | ECB reference rates from Frankfurter (`api.frankfurter.dev`, falling back to `api.frankfurter.app`), with no key. Cached in `currency-rates.json`, refreshed at most every 12 h while the widget is on a dock, and works offline with the last rates (the panel says when it does). Amount, from/to pickers, swap, copy, and a quick list of favourite currencies. The tile shows the live rate. | CoolDock "Converter (units and currency)"; macOS Spotlight conversions |
| **Calculator** | Keypad plus a typed expression, with a safe recursive-descent parser (+ − × ÷ % ^, parentheses, unary minus; no NSExpression, which crashes on bad input). Live "= result" preview, one smart ( ) key, and a history of the last 20 results (click to copy), kept in `calculator.json`. | CoolDock "calculator"; macOS Calculator layout |
| **Bluetooth Battery** | Uses no Bluetooth API and triggers no prompt. Reads `ioreg -r -a -k BatteryPercent` for Apple HID devices (Magic Mouse, Keyboard, Trackpad) and `system_profiler SPBluetoothDataType -json` for AirPods and Beats (left, right, case). The tile shows the lowest level; the panel has per-part bars. Refreshes every 2 min; `system_profiler` runs at most every 10 min, or on open. | ExtraDock "Bluetooth battery" widget; AirBuddy |

### 7.3 Dock features
- **Collapse mode** (ExtraDock "collapse mode"). The dock shrinks to a small glass pill on its edge side and expands when the pointer reaches it. It collapses again 0.6 s after the pointer leaves, but never while a popover, preview, menu or drag is active. It replaces auto-hide when both are on.
- **Custom icon per item** (ExtraDock "custom icons", ActiveDock). Apps, folders, files, links and app groups can show a picked image (copied into `icons/`) or an SF Symbol on a coloured squircle in one of 10 tints. Set it from the tile's right-click › Change Icon or from the paintbrush in Settings › Docks › Items. Restore Default Icon puts the original back.
- **Desktop widget mode** (ExtraDock "desktop-widget mode", macOS Sonoma desktop widgets). The dock sits just above the Finder's desktop icons and behind every window. There is a new template, **+ › Desktop widget board**: a floating, invisible-background board with Clock, Weather, Calendar and System Stats.

### 7.4 Window previews (ExtraDock options, DockDoor layouts)
- **Layout**: Automatic, Thumbnails, or Compact list. In Automatic, apps with more windows than the threshold (default 6) get the compact list. Without Screen Recording, the compact list is always used (it replaces v1's empty placeholder cards).
- **Order**: most recent first (front-to-back stacking order from `CGWindowList`; off-screen windows last) or by title.
- **Include minimized windows**: known minimized windows (through Accessibility) are labelled "Minimized" and can be filtered out.
- **Show previews for hidden apps** on/off.
- **Per-app exclude list** in General › Window previews, and from an app tile's right-click (Don't Preview This App's Windows).

### 7.5 Still later
- Account-connected widgets (Milan keeps v1.x local-only).
- Private-API features: notch layout, reserve screen space, pinning the macOS Dock to one display.
- Photos widget (PhotoKit permission and a picker), IP address, GIF, metronome or clicker, an app-switcher widget.
- Writing to Dogear from LagoonDock (pin/unpin or save the current tab). It's read-only on purpose, so Dogear stays the only writer to its files.
- An icon library (bundled icon packs); v1.1 supports single images and SF Symbols.
- Signing, notarisation, Sparkle and DMG are handled by the release pipeline, not in app code. For a hardened-runtime signature, LagoonDock needs `com.apple.security.device.audio-input` (Voice Memo) and `com.apple.security.automation.apple-events` (Now Playing, Dark Mode toggle).

---

## 8. v1.2 dock behaviour (version 1.2.0, build 3)

Driven by Milan's first test of v1.1 on a notched MacBook (and the CoolDock screen recording). New settings decode with defaults, so v1.1 `state.json` files load unchanged.

### 8.1 Fixes
| Report | Cause | v1.2 fix |
|---|---|---|
| "Why won't the dock attach to the top?" A top dock sat ~32 pt down even with *Stay clear of the macOS Dock and menu bar* off. | `NSWindow.constrainFrameRect(_:to:)` pushed the panel out from under the menu bar, and the panel's `.floating` level is below the menu bar's. | `DockPanel` overrides `constrainFrameRect` and returns the frame unchanged. A top dock that overlaps the menu-bar strip (flush or hanging from the notch) uses a level just above status items (`CGWindowLevelForKey(.statusWindow) + 1`). Popovers from such a dock are raised above it; window previews (`.popUpMenu`) and menus were already higher. |
| "Visible on some windows, absent in others" (hidden over Claude, shown over Chrome). | Full-screen detection treated *any* frontmost window whose bounds equal the screen frame as full screen, so apps that size their window to the whole display hid the dock. | `FullScreenDetector`: candidate windows are layer-0 windows that span the display's width and height (allowing for the notch band, since full-screen windows start below it on notched Macs). **With Accessibility**, a candidate counts only if its app has a window with `AXFullScreen = true` on that display. **Without Accessibility**, it must belong to the frontmost app **and** that display's menu bar must be off screen (no menu-bar or status-item window in the display's top strip). The window list is on-screen only, so full-screen apps on other Spaces never hide docks on the current one. |

### 8.2 Notch: "Hang from the notch" (default)
- Applies to top-edge docks (with *Stay clear…* off) whose band crosses the camera notch. The notch is the gap between `auxiliaryTopLeftArea` and `auxiliaryTopRightArea`, `safeAreaInsets.top` tall.
- The dock attaches flush to the very top. Its band grows by the notch height; that band is solid black (with a short fade below the notch line) so the dock reads as a wider camera housing. Items sit just below the notch line.
- Top corners are square with small inward "ears" like the notch's own; bottom corners use the dock's corner radius.
- Position › **Around the notch**: *Hang from notch* (default) or *Below the menu bar*.
- On displays without a notch, or where the dock doesn't reach the notch, a top dock is simply flush with the top edge (minus *Distance from edge*), over the menu bar.

### 8.3 Swap with the macOS Dock (CoolDock-style)
- Behavior › **Swap with the macOS Dock** (bottom-edge docks), plus a template **+ › Replace my Dock with widgets**. The dock is centred in the macOS Dock's slot.
- While any shown dock swaps, LagoonDock turns on macOS Dock auto-hide (coalesced `killall Dock`), remembering the previous value. It restores it when the last swapping dock is turned off, deleted or hidden, and on quit (synchronously, since the coalesced restart would never run after exit). SIGTERM/SIGINT/SIGHUP are routed through a normal quit.
- Crash safety: the "swap active" flag and the previous value are stored in UserDefaults (`v12.swap.active`, `v12.swap.previousAutohide`). On the next launch LagoonDock adopts that state and the first dock sync keeps or restores it.
- Pointer hits the bottom edge where the Dock reveals (inside the Dock's AX frame when Accessibility is on, anywhere along the edge otherwise): LagoonDock's dock slides down out of view (ease-in, 0.26 s). It slides back up 0.45 s after the pointer leaves the Dock region: the Dock's AX frame plus a margin, or the Dock's `tilesize` (+ magnification) plus 24 pt across the display. It never leaves while a popover, preview or menu of its own is open, and stays away while a mouse button is down (dragging to the Dock).
- Swap replaces collapse and auto-hide while it's on. It only triggers while the macOS Dock is on the bottom edge (Settings warns otherwise).

### 8.4 Auto-hide slides
- Auto-hide and swap now slide the panel along the edge normal (frame animation, 0.26 s ease-in out, 0.24 s ease-out in) until the band and its shadow are off screen; alpha drops to 0 only when the slide ends. If a neighbouring display lies along the slide path, alpha fades with the slide so the dock never flashes on the other display. Full-screen hiding and floating docks still fade.
- Auto-hide waits 0.5 s after the pointer leaves (was 0.7 s), closer to the macOS Dock.
- Collapse mode's re-expand slides the dock body out from its edge instead of scaling it.

### 8.5 Scrolling wide dock
- A dock whose row is longer than its edge allows keeps to the screen length minus margins. The row pans with the pointer's position along the band (linear map with a dead zone of one tile at each end, eased at 30 Hz), with no scroll bar. The ends fade when there are more items beyond them.
- `DockMetrics.itemRects` always hold panned positions, so hit-testing, magnification, window previews and popover anchors follow the pan. Panning pauses while the dock's popover is open.

## 9. v1.2 widget redesign

Milan tested v1.1 and asked for widgets that look like the competitor's: small, dark, data-dense tiles instead of brightly coloured squares. He chose all four parts: a new tile design system, size variants per widget, a widget gallery panel, and per-widget context menus with inline settings. Clean-room: we took the *visual language and density* from CoolDock's public widget catalogue and demo video (near-black tiles, thin lighter border, sparklines, ring gauges, dot grids, round icon buttons, a gallery with search and live previews). We did not copy their layouts, icons, copy or names. All glyphs are SF Symbols, numbers use SF Pro Rounded with tabular digits, and every layout was designed for LagoonDock's own data sources.

### 8.1 Tile design system (`Widgets/TileKit.swift`, `Widgets/WidgetCatalog.swift`)
- **Surface:** near-black vertical gradient (white 13.5% → 7.5%), 0.8 pt border that fades from 16% to 5% white, corner radius = 30% of tile height (9–20 pt). Settings › Widgets › Tiles › Tile surface: **Dark** (default), **Glass** (macOS 26 `glassEffect`, falls back to Dark on 14–15), **Colourful** (the v1.1 gradients, kept for people who liked them).
- **Type scale** (fractions of the tile height, min 7.5 pt): hero number 0.30–0.42 (SF Pro Rounded, `.monospacedDigit()`), title 0.19, body 0.17, caption 0.145. Ink: 94% / 56% / 32% white.
- **Accent per widget**, used sparingly (one ring, one number, one highlight): clock/progress amber, calendar red, water and weather blue, system blue, now playing pink, voice memo red, files teal, notes/bookmarks yellow, utilities violet/amber, currency green.
- **Shared components:** `Sparkline` (Canvas, optional gradient fill, autoscale), `RingGauge` (with centre view), `DotGridProgress` (Canvas; done / now / to come), `MiniBarRow`, `IconToggleButton` (round, filled with the tint when on), `ArtworkThumb`, plus `ThinBar`, `GlyphWell`, `TileDivider`, `AnalogClockFace`, `FlipCard`, `SunArc`, `WaveformBars`, `FaviconLetter`, `CountGlyph`.
- **Performance:** clocks redraw on the existing 1 s `Ticker`; everything else redraws only when its service publishes. Sparklines read short ring buffers (CPU 60 samples, RAM / network in / network out 40 samples at 2 s; voice levels 48 at 0.1 s while recording).

### 8.2 Size variants
`DockItem` gained `size: WidgetSize?` and `widgetStyle: String` (additive; v1.1 files decode with `size = nil`, which maps to the old `wide` flag: wide → Medium, else Small). Setting a size also sets `wide`, so v1.1 code paths stay consistent. Small = 1 tile, Medium = 2 tiles, Wide = 3 or 4 tiles (per widget). Change it from the tile's right-click › **Size**, from **Customize…**, or in Settings › Docks › Items (Size pop-up). Vertical docks always use the Small layout in the taller slot.

| Widget | Small (1) | Medium (2) | Wide (3–4) | Styles |
|---|---|---|---|---|
| Clock & World Time | digital time + date / analog face / 2 flip cards | time + date + 1st world city / analog + date / 4 flip cards | (4) local + 3 world clocks with day/night glyph and offset | Digital, Analog, Flip |
| Weather | icon, temp, city | 5-hour strip / sunrise–sunset arc | (4) now + condition + city, next 4 days hi/lo | Hourly, Sunrise & Sunset |
| System Stats | CPU ring | CPU and RAM sparklines with % | (4) CPU, RAM, SSD (+ battery) rings, ↓/↑ network with dual sparkline | – |
| Now Playing | artwork + play/pause | artwork, title, artist, ◀◀ ▶ ▶▶ | (3) artwork, titles, player, round play button | – |
| Calendar | weekday, date, "n today" | next event with time range, "in 8 min", **Join** button for meetings / 7-day week strip with busy dots | (4) date badge + agenda of next 3 events | Next Event, Week Strip |
| Reminders | count + overdue | 2 reminders with tappable check circles and due labels | (4) 3 reminders + "n more" | – |
| Pomodoro | progress ring with time | phase "Focus 2/4", time, bar, round play button | (3) ring, phase, time, round dots, reset / play / skip | – |
| Clipboard | count | latest clip, 2 lines, age | (4) 3 clip cards, click to copy again | – |
| File Shelf | stacked icons + count badge | icons + count | (3) 5 icons with names, drag files out | – |
| Notes | count | latest note title + snippet + age | (3) latest note + other titles | – |
| Quick Toggles | 2×2 round buttons | 3 round buttons | (4) all 6 round buttons | – |
| Sound | volume ring with speaker glyph | device, %, mute, slider | (3) + other outputs as tappable chips | – |
| Day & Year Progress | dot grid + % | bigger grid, %, "n left" | (3) day, month and year grids side by side | Day, Month, Year |
| Drink Water | ring with glasses | ml today, next reminder, bar, + button | (3) ring, ml, reminder, 7-day bars, + button | – |
| Color Picker | swatch + hex | eyedropper button, hex, 3 recent swatches | (3) eyedropper + 6 swatches, click to copy | – |
| Unit Converter | glyph | 2 quick references | (3) 3 quick references | – |
| Emoji | 2×2 grid | 4×2 grid | (4) 8×2 grid; click copies | – |
| Downloads | count today | latest file icon, name, size · age | (3) 4 latest files, click opens, drag out | – |
| Search | glyph | search pill | (3) longer search pill | – |
| Screenshots | latest thumbnail | 2 thumbnails + count + age | (4) capture button + 4 thumbnails (Quick Look) | – |
| Voice Memo | mic / stop with elapsed | elapsed, live waveform, record button | (3) record button, status, wide waveform, last memo | – |
| Bookmarks | pinned count | 2 bookmarks with letter favicons | (3) 4 bookmarks in two columns | – |
| Currency | 1 FROM → rate TO | rate + swap button | (3) + 3 favourite rates | – |
| Calculator | last result | last expression + result | (3) history + result | – |
| Bluetooth Battery | ring for the lowest device | 2 rings | (3) up to 4 rings (names when ≤ 2) | – |

### 8.3 Widget gallery (`Widgets/WidgetGallery.swift`)
A dark floating panel (820 × 520) that opens above the dock it was called from (below a top dock, beside side docks, centred when opened from the menu bar). Open it from a widget's right-click › **Widget Gallery…**, the **+** tile at the end of any dock that holds widgets, the menu bar › **Widget Gallery…**, or Settings › Widgets › Tiles. It has a search field (focused on open), category chips (All, Time, Productivity, System, Media, Files, Utilities, Weather & Info) with counts, the widget count, an **Add to** dock picker, and one row per widget with **live previews of Small, Medium and Wide side by side**. Click a preview to add that size to the target dock, or drag it onto any dock (it lands before the tile you drop on). Esc, the × button or a click outside closes it. Borrowed in spirit: CoolDock's searchable gallery with live previews; ours shows every size variant per widget in one row.

### 8.4 Context menus and inline settings (`Widgets/WidgetMenus.swift`)
Every widget's right-click menu: **Open…**, its own actions, **Size ▸**, **Style ▸** (where a widget has looks), **Customize…**, **Widget Gallery…**, then the dock's Remove / Dock Settings. Examples: Clock (24-hour, show seconds), Weather (refresh, °F, change city), Now Playing (play/pause, next, previous, open player), Calendar (Join next meeting, open Calendar), Pomodoro (Start Focus / Pause, skip, reset), Drink Water (add / remove a glass, remind me, **Set Interval…**, **Reset Reminder**), Quick Toggles (each toggle as a checkmark), Sound (mute, Output ▸ devices), Downloads, Screenshots, Voice Memo, Currency (swap, refresh), Calculator, Bluetooth. **Customize…** (and Set Interval…) opens a small popover above the tile with size and style chips plus the settings that matter: water interval chips 15/20/30/45/60 min, reminders on/off, goal ±; Pomodoro focus ± 5 min, short break ± 1 min, auto-start, sound; clock 24-hour and seconds; weather °C/°F; calendar look-ahead days.

### 8.5 Dock hooks (kept minimal for the parallel `app/Harbor--dock` branch)
`DockLayout` sizes a widget as `span × tile + (span − 1) × spacing`; `DockController.buildItems` appends the "+" tile (a fixed-ID spacer item, so it doesn't relayout every tick); `DockRootView` renders `WidgetTile(item:)`, the "+" tile and the widget menu; `DockActions` opens the gallery from "+" and accepts `widget:<kind>:<size>` drag payloads. Tiles have no fixed width, so they render correctly at any x offset in a scrolling dock.

### 8.6 Not done / later
- Widgets that need new data sources seen in the competitor's catalogue (stocks, email unread, social follower counts, revenue) — out of scope (local only).
- The vertical-dock variants reuse the small layout; dedicated tall layouts could follow.
- Tile size itself is still per dock (Docks › Appearance). Data-dense tiles read best at 56–64 pt.

---

## 10. v1.3 design tokens (version 1.3.0, build 4)

Milan wrote a design spec for the widget dock (`milan-widget-dock-spec.md`, 21 Dec 2026: "Floating Widget Dock") in web terms. v1.3 translates it to SwiftUI / AppKit (no web view) and makes it the default look, **Dark Glass**. After reviewing mocks he also asked for three more themes, docks that never sit under a visible macOS Dock, and Dock-style magnification for widgets. New settings decode with defaults, so v1.2 `state.json` files load unchanged.

### 10.1 Tokens (`Widgets/HarborTheme.swift`)
| Spec token | Value | In code | Used for |
|---|---|---|---|
| `--dock-bg` | `rgba(18, 19, 23, 0.78)` + blur | `HarborTheme.dockBase`, `dockOpacity` over `NSVisualEffectView` (`.hudWindow`, behind-window) | Docks with Background = Match Theme |
| `--dock-radius` | 22 | `HarborTheme.dockRadius` | Dock band, widget browser |
| `--popover-bg` | `#16171B`, 1 px white 10% | `HarborTheme.popover`, `hairline` | Popovers, widget browser |
| `--tile-bg` | `rgba(28, 30, 36, 0.95)` → `#141518`, top to bottom | `tileTop`, `tileBottom` (+ `tileBorder`, white 8%) | Tile plate |
| `--tile-radius` | 16, continuous | `tileRadius` (`RoundedRectangle(style: .continuous)`; shrinks only on tiles under 48 pt) | Tiles |
| `--text-primary` | `#F5F5F7` | `textPrimary` → `TileInk.primary` | Numbers, titles |
| `--text-secondary` | `#9CA3AF` | `textSecondary` → `TileInk.secondary` (tertiary = 62% of it) | Labels |
| `--accent-water` | `#0EA5E9` | `accentWater` | Water, weather, system, sound |
| water fill | `#0369A1` at 40–55% | `waterFill`, back wave 40%, front wave 55% | Liquid fill |
| water crest / label | `#7DD3FC` / `#E0F2FE` | `waterCrest`, `waterLabel` (+ `waterLabelOnLight` `#041A2B`) | Meniscus, label |
| `--accent-ok` / `warn` / `danger` | `#22C55E` / `#F59E0B` / `#EF4444` | `accentOK`, `accentWarn`, `accentDanger` | Battery levels, overdue, recording, per-widget accents |
| press | scale 0.97, 120 ms, cubic-bezier(0.22, 1, 0.36, 1) | `pressScale`, `press` | Tiles and tile buttons |
| gauge | 650–800 ms damped ease-out | `gauge` (700 ms), `waterDuration` (720 ms), `dampedEaseOut` | Rings, bars, water level |
| wave amplitude | 3–5 px | `waveAmplitudeMin` / `Max` | Liquid fill |

The spec's `saturate(160%)` has no AppKit equivalent: the blur is the system material's own. Per-widget accents on Dark Glass come from the spec's accent set first, then five extra named hues (`HarborTheme.Hue`). Tiles hold no literal colours: they read `ctx.ink` (a `TileInk` resolved per tile from the theme), and shared components read the same ink from the environment.

### 10.2 Themes (Settings › Widgets › Theme)
A theme sets tile surface, text, accents, radii, symbol weight and number weight, the popover / browser appearance, and the background of docks set to **Match Theme**. `WidgetSettings.theme` replaces the v1.2 "Tile surface" picker (old values map across: Dark → Dark Glass, Glass → Smoked Glass, Colourful → Colourful).

| Theme | Tile | Text / secondary | Line (rings, charts) · active fill / glyph | Radius (× tile height, cap) | Numbers · symbols | Dock (Match Theme) | Panels |
|---|---|---|---|---|---|---|---|
| **Dark Glass** (default) | spec gradient, white 8% border | `#F5F5F7` / `#9CA3AF` | widget's accent · widget's accent / white | 0.34, 16 | semibold · semibold | `rgba(18,19,23,0.78)` over dark blur, radius 22 | `#16171B`, dark |
| **Contrast** | alternating `#FFFFFF` and `#161616` by position among the dock's widgets | `#111111` / `#5C5C61` on white; `#FFFFFF` / `#B0B0B5` on black | orange `#CF3A1A` · orange / white on white tiles; lime `#D4F24A` · lime / `#111111` on black tiles | 0.36, 28 | semibold · semibold | `#D9D9DC` at 72% over light blur, radius 26 | `#F4F4F5`, light |
| **Frosted Blue** | small: `#3577EA` → `#2A66DC` with a soft top highlight; medium / wide: frosted-white lip (`#F5F7FB` → `#DDE7F8` → `#3F7FF0` in the top 11%) then blue to `#2A66DC`; 1 px white border | white / `#F1F6FF` | white · white pill / `#1F54C4`; tracks white 35% | 0.41, 38 | medium · medium | `#DDE3EE` at 72% over light blur, radius 26 | `#EEF0F4`, light |
| **Clear Glass** | white 78% over glass (macOS 26 `glassEffect`), 1 px white 90% border | `#1B2530` / `#46525F` | `#1B2530` · lime `#C5EE4F` / `#1B2530`; tracks `rgba(27,37,48,0.12)` | 0.37, 24 | medium · light | white 45% over light blur, radius 26 | `#F3F6F9`, light |
| Smoked Glass (legacy) | v1.2 Glass surface | v1.2 inks | widget's accent | 0.30, 20 | semibold | as Dark Glass | dark |
| Colourful (legacy) | v1.1 gradients | white | white | 0.30, 20 | semibold | as Dark Glass | dark |

Approximations, all deliberate:
- **Frosted Blue.** The catalogue's tiles are 170 pt tall and split white (numbers, dark text) over blue (controls, white text). Dock tiles are 44–72 pt and their layouts are not split top / bottom, so every dock tile keeps its content on blue with white text. Small tiles are solid, as in the catalogue's own dock strip; medium and wide tiles keep the frosted white as a lip inside the top padding (content starts at 12% of the height, the lip ends at 11%). White on `#3577EA` is 4.2:1 and on `#2A66DC` 5.2:1.
- **Clear Glass** on macOS 14–15 draws the pane straight onto the dock's blur instead of giving each tile its own blur view (an AppKit blur per tile would not follow hover and press scaling). "Thin icon strokes" are SF Symbols at light weight.
- **Contrast.** Semantic colours collapse to the two accents (battery low and overdue use the orange family). Event and reminder colours from Calendar are replaced by the tile's accent in all three new themes.
- Weather glyphs are multicolour only on Dark Glass and the legacy looks; elsewhere they take the text colour.
- A tile with its background off (10.4) on a light theme uses dark-on-light ink, since it then sits on the light dock.

### 10.3 Typography and density
- System font everywhere in tiles (SF Pro; the v1.2 rounded design is gone). `TileChrome` applies `.monospacedDigit()` to the whole tile and `PopoverController` / the browser do the same for panels, so every clock, timer, counter, currency value and percentage has tabular digits. `ctx.number` takes its weight from the theme.
- Timers use two-digit minutes (`Format.duration` → `00:00`) and the stopwatch `00:00.0`, so a ticking value never changes width.
- "One metric, one label, one visual" trims: small Clock (time + one line with the date and AM/PM), wide Pomodoro (no "n today"), wide Voice Memo (no last-memo line), Drink Water (rebuilt), Stocks (new). Wide tiles that are several columns (System Stats overview, world clocks, day / month / year) keep one metric + label + visual per column.

### 10.4 `framed` (tile background per item)
`DockItem.framed` (default true). Right-click › **Tile Background**, and the same switch in Customize…. With it off, `TileChrome` draws no plate but still clips the content to the tile's rounded shape, so animated fills stay inside it.

### 10.5 What changed per widget
| Widget | Change |
|---|---|
| All | Themed ink, token accents, tabular digits, press feedback, symbol weight from the theme; round buttons take the theme's fill and glyph colours. |
| Drink Water | Rebuilt as a liquid fill (`Widgets/LiquidFill.swift`): `Canvas` in a 30 fps `TimelineView`, two sine layers at different wavelengths and speeds, crest line with a soft glow, 3–7 bubbles. Level = today ÷ goal, eased over 720 ms. **A click logs a glass** (label bounces on a spring, the surface swells briefly); the panel moved to right-click › Reminders & Goal… and has the glass, goal stepper, presets 15 / 20 / 30 / 45 / 60 min, a 5-minute stepper and Reset today. Small: `n/goal` + "glasses". Medium: ml + status. Wide: + 7-day bars. Still surface under Reduce Motion and in previews. |
| System Stats | Styles: Overview (v1.2 layouts), CPU, RAM, Storage, Battery, Network. Rings for all four gauges; sparklines for CPU, RAM and network. Ring colours for storage and battery follow ok / warn / danger. |
| Clock | Analog face and flip cards use theme inks. |
| Calendar | Week strip's "today" cell uses the theme's fill and glyph colours. |
| Pomodoro | Focus = danger, breaks = ok (line colour on other themes). |
| Voice Memo | Flat waveform and no pulsing under Reduce Motion. |
| Rings and bars | `RingGauge` and `ThinBar` animate value changes (700 ms), not under Reduce Motion. |

### 10.6 Added
| Widget | Behaviour |
|---|---|
| **Stopwatch** (Time) | Start / stop, lap, reset; state lives in `StopwatchModel` for as long as LagoonDock runs. Small: time + status. Medium: + start-stop. Wide: + reset and lap. Panel: big readout, Lap / Reset, Start / Stop, lap list with lap and split times. |
| **Stocks** (Weather & Info) | Manual watchlist (`stocks.json`). **No live quotes**: no keyless source could be confirmed as reliable and permitted, and LagoonDock stays account-free. Add symbols and log prices by hand (last 30 kept); the tile shows the last price, the change between the last two entries and a sparkline of the entries, or "No data source" until a price is entered. |
| System Stats styles | Storage ring, Battery / CPU / RAM rings, Network sparkline (see 10.5). |

27 widget types in total. "Analytics" and other account-based widgets stay out (local only; v1.4 adds GitHub as the first account-connected widget, see §11).

### 10.7 Motion and accessibility
- **Press:** `TilePressStyle` on every button inside a tile; whole tiles scale to 0.97 while the primary button is held on them (`DockViewModel.pressedID`, latched in the 30 Hz tick so drag-to-reorder is untouched).
- **Reduce Motion** (`accessibilityReduceMotion`, and `NSWorkspace.accessibilityDisplayShouldReduceMotion` in the controller): no wave, bubble or waveform loops, instant gauges, no widget magnification.
- **Popovers** stay anchored to their tile (NSPopover on the tile's rect), close on outside clicks (transient + a global mouse monitor) and on **Esc** (a local key monitor, plus a global one that works when Accessibility is granted).
- **Browser:** search and category chips filter `WidgetKind.allCases` together; every registered widget has a category, a blurb and search text.

### 10.8 Never under a visible macOS Dock (`SystemDockPresence`, `DockController.clearOfSystemDock`)
- The Dock counts as visible when `com.apple.dock` `autohide` is off. Its strip comes from the Accessibility frame (exact ends) or, without Accessibility, from `screen.frame` vs `screen.visibleFrame` on the Dock's edge (whole edge).
- An edge dock on the same edge of that display whose band would intersect the strip is moved, whatever *Stay clear of the macOS Dock and menu bar* says: **Sit above it** (default; just past the Dock with the normal edge gap), **Sit beside it** (needs the exact frame and room; also honoured for docks with *Sit right beside the macOS Dock*; otherwise falls back to above), or **Allow overlap**. Position › *When the macOS Dock is visible*.
- Swap mode is untouched (it turns Dock auto-hide on). Top docks are never affected.
- Re-evaluated on `com.apple.dock.prefchanged` (0.3 s and 1.2 s later, once the Dock has settled), on the 1 s slow tick (auto-hide, edge, size, magnification, the Dock's frame, every screen's visible frame) and on display changes.

### 10.9 Widget magnification (`DockMetrics.magnified`, `MagnifiedWidgetTile`)
- `DockConfig.widgetMagnification` (default 1.15; 1.0 = off; slider 1.00–1.30 in Docks › Appearance). App icons keep their own setting.
- The widget under the pointer is at full scale anywhere across its width; other widgets ease to 1 over 1.5 tiles of distance from their nearest edge (cosine falloff). Items are pushed outward so nothing overlaps, the point under the pointer stays fixed (so hover hit-testing on the base layout always matches what is drawn), tiles grow away from the screen edge, and the band lengthens to hold the row. The panel keeps extra margin for this.
- Smooth and sharp: the magnified rects animate on a critically damped 0.2 s spring between the 30 Hz pointer samples, and the tile is **re-laid out** at the interpolated size each frame (an `Animatable` wrapper), not bitmap-scaled.
- Off while the dock's popover is open, a menu is open, a drag is in progress, in collapse mode, and under Reduce Motion (a soft highlight marks the hovered widget instead). Popover anchors therefore use the unmagnified rects. Press feedback applies on top.

### 10.10 Not done / later
- A live quote source for Stocks (would need a provider whose terms allow it; probably a key).
- Frosted Blue's two-tone tile at catalogue height, if tall widget boards are added.
- Dedicated tall layouts for vertical docks (still the small layout).


---

## 11. v1.4 GitHub widget (version 1.4.0, build 5)

Milan asked for a GitHub widget: LagoonDock's first account-connected widget (27 → 28 widget types; new gallery category **Developer**). It is built on the v1.3 tile kit, reads every colour from the active theme, and adds no dependency. Clean-room: the contribution calendar is GitHub's public concept and comes from GitHub's own API; the layouts are LagoonDock's, the glyph is an SF Symbol (`chevron.left.forwardslash.chevron.right`), and GitHub's logo is not used.

Files: `Widgets/GitHubModels.swift` (Keychain, cached snapshot, API reply types), `GitHubService.swift` (fetching, states), `GitHubWidget.swift` (tiles, grid), `GitHubPanel.swift` (panel, account form, Permissions row).

### 11.1 Connecting (Settings › Widgets › GitHub; the widget's panel when not connected)
- **Personal access token.** `SecureField` + **Connect**; **Create a token…** opens `https://github.com/settings/personal-access-tokens/new`. The token is validated with `GET /user` before anything is stored. When connected: avatar, @login, **Disconnect**, Refresh, last-updated time.
- **Permissions shown in the form (read-only):** fine-grained: Pull requests: Read, Issues: Read, Metadata: Read, Notifications: Read where GitHub offers it (GitHub's REST docs say the notifications endpoints do not work with fine-grained tokens, so today that means a classic token), optional Commit statuses: Read for CI dots. Classic: `repo`, `read:user`, `notifications`.
- **Username-only mode.** A username and no token: public data straight away, with a note on what a token adds.
- **GitHub Enterprise.** Optional API base URL (default `https://api.github.com`; Enterprise Server `https://HOST/api/v3`, whose GraphQL endpoint is derived as `https://HOST/api/graphql`). Only `https` is accepted, and it can only be changed while disconnected.

### 11.2 Token storage and privacy
- The token is stored **only** in the macOS Keychain: generic password, service `com.inertiaprojects.lagoondock.github`, account `personal-access-token`, via `SecItemAdd` (login keychain; the data-protection keychain needs entitlements an unsigned build does not have). It is read off the main thread, kept in memory while LagoonDock runs, and never written to `state.json`, `github-cache.json`, `NSLog` or an export.
- `state.json` holds only `githubLogin`, `githubTokenStored` (so LagoonDock never touches the Keychain for people who have not connected), `githubBaseURL`, `githubGreen`.
- Requests go only to the API base (Bearer token) and to the avatar URL GitHub returns (no token). An ephemeral `URLSession` with no cookie or credential storage; a task delegate refuses redirects to another host, so the token cannot follow one.
- **Disconnect** deletes the Keychain item, `github-cache.json` and `github-avatar.png`.
- Settings › Permissions has a **GitHub** row under *Accounts*: Connected · @login / Public data only / Not connected, with Account….

### 11.3 Data sources
| Data | Request | Notes |
|---|---|---|
| Identity | `GET /user` (token) or `GET /users/{login}` (public) | login, name, avatar, public repos, followers. Without a token it is asked at most hourly. |
| Contribution calendar, last year | GraphQL `viewer { contributionsCollection { contributionCalendar { totalContributions weeks { contributionDays { date contributionCount contributionLevel color weekday } } } } }` | `contributionLevel` gives the four intensity steps. Today = the entry for the Mac's date; this week = the last calendar week. |
| Streaks | computed from the calendar | Current: days in a row ending today, or yesterday while today is still empty. Longest: within the year fetched. |
| CI state of open PRs | same GraphQL request: two `search(type: ISSUE)` aliases (authored, review-requested) returning `url` and `commits(last: 1) … statusCheckRollup { state }` | One request for every dot. If the server rejects it, the calendar is asked for alone and rows have grey dots. |
| Awaiting my review | `GET /search/issues?q=is:open is:pr review-requested:@me archived:false` | `total_count` + top 10 by last update. |
| My open PRs | `GET /search/issues?q=is:open is:pr author:@me archived:false` | same |
| Assigned issues | `GET /search/issues?q=is:open is:issue assignee:@me archived:false` | same |
| Unread notifications | `GET /notifications?per_page=50` | Count of the first page, shown as "50+" when the `Link` header has a next page. 403 / 404 marks notifications as unavailable for this token. |
| Public activity (no token) | `GET /users/{login}/events/public?per_page=100` | Counted per day for the last 35 days: pushes, opened PRs and issues, reviews, new repositories. Levels are relative to the busiest day. It is public activity, not the real contribution count, and the UI says "public". |

### 11.4 Fetching
- Every 5 minutes while a GitHub tile is in an enabled, shown dock (`HarborStore.hasWidget(.github)`, checked by a 60 s timer), when a tile first appears, when the panel opens (unless fetched in the last 30 s), and on Refresh.
- **Conditional requests:** each GET stores its `ETag` (or `Last-Modified`) in the cache and sends `If-None-Match` / `If-Modified-Since`; a 304 keeps that part of the saved data.
- **Rate limits:** every reply's `X-RateLimit-Remaining`, `X-RateLimit-Reset` and `Retry-After` are read. A 403 / 429 that is a rate limit, or a remaining quota of 2 or less, blocks all requests (including Refresh) until the reset time.
- **Cache:** `github-cache.json` holds the last snapshot and the validators, never the token; `github-avatar.png` the avatar. The tile shows this at launch and offline, with "Updated n min ago" in the panel.
- A failure in one part (say, notifications not allowed) costs only that part and is listed in the panel's footer; 401, a rate limit or no connection end the refresh and keep the previous data.

### 11.5 States
| State | Tile | Panel |
|---|---|---|
| Not connected | glyph + "Connect" | sign-in form |
| Loading, nothing cached | "Loading…" | spinner |
| OK | data | data + "Updated …" |
| Bad token (401) | warning glyph + "Token invalid" | banner with Account…; cached data stays |
| Rate limited | cached data + amber dot | "Rate limited by GitHub. LagoonDock will try again after hh:mm." |
| Offline | cached data + amber dot ("Offline" if nothing cached) | "Offline. Showing the last saved data." |
| Other error (403, 5xx, Keychain unreadable) | cached data + amber dot | the message |
| Style needs a token (username-only) | key glyph + "Needs a token" | note on what a token adds |

### 11.6 Tiles (each: one metric, one label, one compact visual)
| Style | Small (1) | Medium (2) | Wide (4) |
|---|---|---|---|
| **Contributions** (default) | today's count · "today" · 7-day dot row | streak · "day streak" · grid of ~16 weeks | grid of ~26 weeks + To review, My PRs, Notifs (username-only: Today, Week, Streak) |
| **Pull Requests** | count awaiting review · "to review" · pull glyph | count · "to review" · top two titles with CI dots | To review, My PRs, Issues |
| **Notifications** | unread · "unread" · bell | bell · unread · "unread" | Unread, To review, My PRs |

- `ContributionGrid` is a `Canvas`: weeks as columns, Sunday on top, rounded cells, cell size = the largest that fits the weeks asked for.
- **Colour:** the theme's accent for this tile (`ctx.accent`: indigo on Dark Glass, the theme's line colour elsewhere) at 36 / 56 / 78 / 100% for levels 1–4, and the theme's track colour for empty days. **GitHub green** (Customize…, or Settings › Widgets › GitHub) swaps in a green ramp with a dark and a light variant.
- Gallery and Settings previews show sample data until an account is connected; they never fetch.

### 11.7 Panel and menu
- **Panel (380 × 540):** header with avatar, name and @login (click opens the profile), Refresh, Account…; problem banner; grid of 30 weeks with the year's total and today / week / streak / longest; **Needs your review**, **Your pull requests**, **Assigned issues** (count pill, Open all, up to 5 rows: CI dot, title, `owner/repo #n`, age; a click opens the browser and closes the panel); **Notifications** row → `/notifications`; footer with the last-updated time and any partial failures.
- **Right-click:** Show GitHub Panel, Open GitHub, Open Notifications, Refresh, Size ▸, Style ▸, Tile Background, Customize… (size, style, GitHub green grid, Account…), **Account…** (opens Settings › Widgets with the GitHub section moved to the top), Widget Gallery….

### 11.8 Not done / later
- OAuth device flow (would need a registered GitHub App / OAuth app client ID); sign-in is by token only.
- Notifications for fine-grained tokens (GitHub does not offer it), a list of notification threads, marking as read.
- Multiple accounts; per-repository filters; review-requested teams as a separate count.
- Not run on a Mac yet: see README "Known gaps and risks".

---

## 12. v1.5 more widgets, themed, with LagoonDock's own icons (version 1.5.0, build 6)

Milan asked for more widgets, all in the v1.3 theme, and for new icons ("clipboard, shelf and others"). LagoonDock goes from 28 to **90 widget types**, each in small, medium and wide. All 62 new ones are local: no accounts, and no network except the public-IP lookup, which only runs on a click.

### 12.1 Code
`Widgets/Extra/WidgetKindExtra.swift` holds one metadata table (`WidgetMeta`) and the shared layouts `SimpleTile`, `GaugeTile` and `ToolTile`. The older `switch` statements fall through to it, so a new widget touches the enum case, the table row, its icon, and its tile/detail views. `ExtraShared.swift` has the shared popover rows. New gallery category: **Focus & Health**.

### 12.2 Theme
Every new tile reads its colours and weights from `ctx.ink` / `ctx.accent`, so it follows all six themes. Accents come from the v1.3 tokens, one per category. Popovers use the theme's panel background and light/dark scheme, like the older ones.

### 12.3 Icons
`Widgets/Icons/HarborIconData.swift` has one icon per widget type, drawn for LagoonDock on a 24 × 24 grid as plain shape data: a rounded outline with a soft 22% fill. `HarborIcon` draws them in the current theme colour (thinner on Clear Glass), and `HarborIcons.menuImage` makes template images for native menus. They replace SF Symbols wherever a widget is identified: tiles, popover headers, gallery, settings, empty states. SF Symbols stay for controls (play, trash, plus) and for glyphs that carry data (weather, moon phase, gallery category chips).

### 12.4 Widgets

| Group | Widgets |
|---|---|
| Time | Timer, Countdown, Month Calendar, Moon Phase, Date & Week, **Time Tracker** (split at midnight), **Alarm** (daily, rings up to 60 s), **Date Calculator**, **Meeting Planner** |
| Productivity | Counter, To-Do, Metronome, **Snippets**, **Goals**, **Journal**, **Flashcards** (Leitner boxes), **Expenses** |
| System | CPU, Memory, Disk Space, Network Speed, Mac Battery, IP Address, Running Apps, Keep Awake, **Drives** (eject), **This Mac**, **Top Processes** (`/bin/ps`, every 15 s on a dock) |
| Media | **Photo Frame** (small decoded copies, every 30 s), **Ambient Noise** (white, pink, brown, generated live) |
| Files | **Recent Files** (Spotlight, 7 days), **Folder Peek**, **Quick Links** |
| Focus & Health | Breathing, Eye Rest, Habits, Daily Quote, **Mood**, **Sleep Calculator**, **Fasting Timer**, **Intervals**, **Caffeine** (5-hour half-life estimate) |
| Utilities | Password Generator, QR Code, Text Tools, Randomizer, Lorem Ipsum, **Tip & Split**, **Loan Calculator**, **Decider** |
| Developer | Unix Time, Hash, JSON Formatter, Number Base, Encode / Decode, **Aspect Ratio**, **Contrast Checker** (WCAG), **Gradient Maker**, **Regex Tester** (stops after 0.33 s), **JWT Decoder** (never stored, signature not checked), **HTTP Status**, **Unicode Inspector** |

Bold ones are the second batch. Still later: context-menu actions for the new widgets, bespoke wide layouts for the tool widgets, and more account-connected widgets.

Not run on a Mac yet: compiled in CI only.

### 12.5 Light and dark behaviour

- A tile sets its own colour scheme from its ink, so its glass, system colours and accents never follow macOS or the dock around it.
- Popovers and the widget browser take their scheme from the theme. Settings follows macOS.
- Accents are adaptive tokens (`HarborTheme.adaptive`): bright on dark surfaces, deep on light ones. Don't add fixed accent colours or `.orange` / `.green` text.
- Drink Water uses paler water with a navy label on light tiles and panels. The moon is drawn, because a one-colour symbol inverts the lit side on light panels.

---

## 13. v1.6 hover panels and Quick Add (version 1.6.0, build 7)

Milan shared a reel of a widget dock whose panels open on hover and asked for that behaviour in LagoonDock's docks. The behaviour is borrowed; layout, icons, colours and wording are LagoonDock's own.

### 13.1 Hover panels
- `Dock/DockFlyout.swift` owns one transparent, display-sized panel. Inside it the visible panel animates from the tile's rect to its full size (spring, response 0.34, damping 0.80), and between widgets it keeps its frame and reshapes. Reduce Motion fades instead.
- Opening waits for `settings.widgetHoverDelay` (0.3 s); moving to another widget while one is open takes 0.12 s. It closes 0.28 s after the pointer leaves the tile, the gap and the panel, unless a menu, dialog, drag or text field in it is in use.
- A click pins the panel: it takes the keyboard and stays until a second click, a click elsewhere, or Esc. A panel closed that way doesn't reopen until the pointer has left the tile.
- The window ignores the mouse except over the visible panel (`DockFlyout.tick`, driven by the docks' 30 Hz pointer tick), so everything around it stays clickable.
- `PopoverController` stays the only API widgets use (`isShown`, `close()`). With **Settings › General › Widget panels** off, clicks open the old popovers and nothing opens on hover.

### 13.2 Quick Add
- `Core/QuickAddParser.swift` reads one line with `NSDataDetector` plus rules for ranges ("1-2pm"), lengths ("for 45 minutes") and offsets ("in 20 minutes"). It all runs on the Mac. English only for the rules.
- A time makes an event (60 minutes unless said otherwise); a bare day, no date, or "remind me to" makes a reminder. The reading is shown while typing and can be switched. "at 3" with no am or pm means 15:00 for hours 1 to 6.
- The field is in the Quick Add widget and in the Calendar and Reminders panels. Saved items go to the default calendar or list, with Undo. ⌃⌥⌘A opens the Quick Add widget when it's on a dock.

### 13.3 Panels
- Now Playing: position (drag to seek), the player's volume, shuffle and repeat, through the same AppleScript as before.
- Weather: feels like, humidity, chance of rain, wind, peak UV, sunrise and sunset.

### 13.4 Later
Live lyrics (needs a licensed source), an earnings widget (Stripe or Shopify), repeating events in Quick Add, dictation.

CI drives a real dock with a scripted pointer (`Debug/SnapshotRenderer.swift`, `hover-check` and `quickadd-check` lines in the snapshot log) and films it.

## 14. v1.7 liquid panels (version 1.7.0, build 8)

Milan asked for the watery feel of the reel: the panel is part of the dock instead of a card above it.

- `Dock/LiquidSurface.swift` treats the band and the panel as two distance fields joined by a smooth minimum, and traces the zero line with marching squares on a 4 pt grid. The swell, the neck and the curved base all come from that one formula.
- `DockFlyout` moves the panel's four sides on separate springs, stepped by a display link. Rising, the column spreads after it breaks out; moving sideways, the leading side runs ahead. Speed increases how far the shapes cling (`pull`) and how domed the front is (`radius`).
- While joined, the dock takes the panel's colour and outline (`DockViewModel.flyoutJoined`) and its tiles stop magnifying. The liquid leaves the band clear, because the tiles are in the dock's own window below it.
- Panels float with a gap when the dock's background is invisible or there is no room against the band. Reduce Motion fades.
- v1.7.1, "a bit stronger, more wobble": three loose springs follow the panel's speed and ring on after it stops. `lean` trails the far end, `slosh` tips a wave across it, `belly` bulges the sides while the far end sinks. They bend the coordinates the field is sampled at, so the outline stays one closed curve. `LiquidRipple` runs two swells along the band when a panel breaks out or sinks in. Content sways with half the lean and is masked by the outline.

---

## 15. v1.8 dock basics, colours and toolbar (version 1.8.0, build 10)

- **Trash** (`Dock/TrashStore.swift`): lists `~/.Trash` (Full Disk Access). The original place comes from Finder's records in `.DS_Store` (`ptbL`/`ptbN`), else from what LagoonDock itself moved (`trash-origins.json`). Put Back picks a free name rather than overwrite. Emptying asks, then uses Finder.
- **Running-apps folder and minimised windows** (`Dock/OpenApps.swift`): tiles made at run time, never saved. Minimised windows come from Accessibility once a second, off the main thread.
- **Folder and group panels** (`Dock/FolderPanels.swift`): Quick Look, drop to copy, and a held file opens a group after 0.6 s so it can be dropped on an app inside.
- **Big windows** (`Dock/BigWindows.swift`): once a second, the frontmost ordinary window per display. If it fills the visible frame (20 pt tolerance), the dock hides as if on auto-hide, or the window is cut to end 6 pt before the dock. An app that restores its size three times within 10 s is left alone and the dock hides. Edge docks only.
- **Colours** (`Core/Palettes.swift`, `Settings/LooksEditor.swift`): dock background gains gradients and pictures; `TilePlate` gives each dock its own widget background (theme, colour, picture). It reaches the tiles through `\.dockLook`. Tiles on a plate use one ink, white or near-black, whichever contrasts more. 24 palettes, 4 more from any picture, 16 ready-made docks that swap widgets and keep everything else. Panels keep the theme's colours.
- **Toolbar** (`Dock/ToolbarStrip.swift`, `Dock/SystemControls.swift`): a separate panel beside the dock that can never become key. Front-app commands are keyboard shortcuts posted to that app, with key codes looked up in the current layout.

### Later
- Trash on other volumes, choosing the display for the brightness slider, editing the toolbar's app commands.
