# Harbor

Extra docks on every display, a library of live local widgets, and instant macOS Dock presets, all in one menu-bar app by Inertia Projects.

- **Product spec, research and scope:** [SPEC.md](SPEC.md)
- **Bundle ID:** `com.inertiaprojects.harbor`. Requires macOS 14 Sonoma or later. Direct download (no sandbox).
- **Version:** 1.2.0 (build 3). What changed in v1.1: [SPEC.md §7](SPEC.md#7-v11-version-110-build-2). v1.2 dock behaviour: [SPEC.md §8](SPEC.md#8-v12-dock-behaviour-version-120-build-3).
- **Data:** `~/Library/Application Support/com.inertiaprojects.harbor/` (`state.json`, `clipboard.json`, `notes.json`, `shelf.json`, `water.json`, `pomodoro.json`, `colors.json`, `emoji-recent.json`; v1.1 adds `currency-rates.json`, `calculator.json`, `dock-backups/`, `icons/`). Voice memos go to `~/Music/Harbor Memos/`.

## Build
CI builds a universal binary with `swift build -c release` and wraps it with `scripts/bundle-app.sh Harbor`. A green build is published as the GitHub prerelease **`nightly-Harbor`** (`Harbor.zip`). Locally on a Mac:

```sh
cd apps/Harbor && swift build -c release && cd ../.. && scripts/bundle-app.sh Harbor && open dist/Harbor.app
```

---

## Morning test checklist

### 0. Install
1. Download `Harbor.zip` from the `nightly-Harbor` prerelease, unzip it, and move `Harbor.app` to `/Applications`. Use /Applications, not Downloads: login items and permissions are more reliable there.
2. **Right-click › Open** the first time. The build is ad-hoc signed, so Gatekeeper warns.
   If macOS says it is "damaged", run `xattr -dr com.apple.quarantine /Applications/Harbor.app`.
3. A dock icon appears in the **menu bar** (Harbor has no Dock icon). The **Welcome** window opens.

### 1. Permissions (Welcome window, or menu bar › Permissions & Welcome…)
Grant each one and watch its pill turn green. The window refreshes on its own.

| Permission | Grant it to test |
|---|---|
| Accessibility | window focus/close/minimize from previews, notification badges, paste-on-click in Clipboard |
| Screen Recording | window preview thumbnails (macOS may ask you to quit and reopen Harbor) |
| Automation | Now Playing (Music/Spotify) and the Dark Mode toggle. Prompts appear on first use. |
| Calendars / Reminders | Calendar and Reminders widgets |
| Notifications | Pomodoro end and water reminders |
| Microphone (v1.1) | Voice Memo widget; asked on the first recording |
| Open at login | switch in Welcome or General |

> Each new nightly build is a new ad-hoc identity, so macOS may forget Accessibility and Screen Recording. If Harbor says a permission is missing but System Settings shows it on, remove Harbor from that list with **−** and add it again.

### 2. Docks (priorities 1–2)
- [ ] On first launch, a **"Widgets"** dock sits bottom-left beside the macOS Dock. A second **"Apps"** dock (right edge, vertical) exists but is off. Turn it on from menu bar › Docks › Apps.
- [ ] Hover icons: they **magnify** and show a **name label**.
- [ ] Click an app to launch or switch to it. Right-click it for Show/Hide/Quit, Show in Finder and Remove from Dock.
- [ ] Drag apps, files or folders from Finder **onto the dock** to add them. Drop a file **on an app icon** to open it with that app. Drop on **Trash** to delete it.
- [ ] Click the **Downloads** folder tile to open a pop-up grid. Drag a file out of it.
- [ ] Settings › Docks: create a **floating** dock (+ › Floating dock), then drag it by its rim. Try **Vertical layout**.
- [ ] Settings › Docks › + › **Dock on every display (apps)**: copies your macOS Dock apps into a Harbor dock shown on every screen, with running apps (ExtraDock-style). Pair it with General › "Auto-hide the macOS Dock".
- [ ] Drag a tile along the dock to **reorder** it, or onto another Harbor dock to move it there. Drop a tile on the **Trash** tile to remove it.
- [ ] Settings › Docks › Position › **Show on: Every display** with an external monitor connected: one dock per screen. Unplug and replug: docks follow. Try **Chosen displays**.
- [ ] Appearance: icon size, Glass/Tinted/**Invisible**, tint colour, the style buttons (Midnight/Frost/Ocean/Sunset), running indicator dot/line.
- [ ] Behavior: **Auto-hide** (push the mouse to that screen edge to reveal it), **Show running apps** (the Apps dock acts as a dock replacement), hide in full screen (open any app full screen: Harbor docks vanish).
- [ ] App Group: Items › Add Item › App Group › Add Apps…; click the group tile in the dock.
- [ ] Profiles: menu bar › Harbor Profiles › switch between "Widgets only" and "Everything". **⌃⌥⌘P** cycles. **⌃⌥⌘D** hides or shows all docks.
- [ ] Badges: with Accessibility on, an app showing a red badge in the macOS Dock (Mail/Messages) also shows it in Harbor.

### 3. macOS Dock presets (priority 3)
- [ ] Settings › macOS Dock Presets shows **"Original Dock (backup)"**, captured at first launch.
- [ ] Rearrange the real Dock, then press **+** to save it as "Coding". Change the Dock again and save "Meetings".
- [ ] Menu bar › click a preset (or **⌃⌥⌘1/2/3**): the Dock restarts with that layout. **⌃⌥⌘0** restores the backup.
- [ ] Edit a preset: remove/reorder apps, **Add Spacer**, Add Apps…, "Apply these Dock settings too" (auto-hide/size/position), "Open apps" on apply, wallpaper, Harbor profile.
- [ ] Settings › Automation › Add Rule: "When an app launches" + Xcode (or any app) → preset "Coding". Launch the app and the Dock switches once.
- [ ] Shortcuts app: an "Open URL" action with `harbor://preset?name=Coding` switches the preset. It can be attached to a Focus automation.

### 4. Window previews (priority 4)
- [ ] With Screen Recording on, hover a running app with several windows (Finder, Safari) for about ½ s to see thumbnail cards.
- [ ] Click a card to focus that window. Use the **–** and **×** buttons (needs Accessibility).
- [ ] Without Screen Recording, cards show titles only. General › Window previews has the delay, size and "current Space only" settings.

### 5. Widgets (click a tile for its panel; right-click › Size)
- [ ] **Clipboard**: copy a few things, then search, pin, and click to copy. Paste-on-click is in the ⋯ menu.
- [ ] **Shelf**: drop files on the tile, then drag them out of the panel. AirDrop all, Clear.
- [ ] **Pomodoro**: start, then pause/skip/reset. Set durations in Settings › Widgets (set Focus to 1 min to test the notification).
- [ ] **System Stats**: CPU ring, wide bars, panel with sparkline, RAM, disk, battery, network.
- [ ] **Now Playing**: play something in Music or Spotify, then play/pause/next. Allow Automation when prompted.
- [ ] **Calendar** and **Reminders**: allow access, then check upcoming events (Join button for Zoom/Meet/Teams links), tick off a reminder, and add one.
- [ ] **Quick Toggles**: Dark Mode, Keep Awake, Hidden Files (restarts Finder), Desktop Icons, Hide Dock, Mute, Sleep Display.
- [ ] **Sound**: volume slider, mute, output device switch.
- [ ] **Notes**: add a note and type; it persists after you quit and relaunch.
- [ ] **Clock**: add world clocks (type a city), 24h switch. **Day & Year Progress** (add from Add Widget).
- [ ] **Drink Water**: add glasses, 7-day bars, reminders toggle.
- [ ] **Color Picker**: Pick, then click anywhere on screen. The HEX is copied; click RGB/HSL/SwiftUI to copy those.
- [ ] **Converter**, **Emoji** (search "heart"), **Downloads** (allow folder access), **Search** (type an app name, then Return).
- [ ] **Weather**: search a city in the panel (or Settings › Widgets), °C/°F.

### 6. New in v1.1
Add the new widgets from Settings › Docks › Items › Add Widget, or from Settings › Widgets (the + on each card).

**Robustness (please try to break these)**
- [ ] Switch presets quickly with ⌃⌥⌘1, ⌃⌥⌘2, ⌃⌥⌘1. The Dock should restart at most about once every 1.5 s and end on the last preset.
- [ ] Menu bar › **Undo Last Dock Switch** (or ↶ in Settings › macOS Dock Presets) puts back the Dock as it was before the last switch. Undo again to go one more step back.
- [ ] Edit a preset, remove every app, and apply it. Harbor asks first. Rules never apply an empty preset.
- [ ] Right-click a tile on an **auto-hide** dock and wait with the menu open. The dock must stay visible, and no window preview should appear over the menu.
- [ ] Hover Safari or Finder with several windows, move **slowly** up into the previews (they must stay open), then click a card. **That exact window** must come to the front, including when two windows have the same title.
- [ ] Click a card for a minimized window: it un-minimizes and comes to the front.

**Widgets**
- [ ] **Screenshots**: take one with ⇧⌘4. Within about 10 s it appears in the tile and the panel. Click a thumbnail for Quick Look (← → to browse), double-click to open it, drag one into Mail or Messages, and right-click › Copy Image, then paste. If you changed the save location in ⇧⌘5 › Options, Harbor follows it. Allow Desktop access when macOS asks.
- [ ] **Voice Memo**: click the red button. Allow the microphone, speak, and watch the level ring and timer. Stop, then play the memo back. Right-click › Rename, Show in Finder (`~/Music/Harbor Memos`). Close the popover while recording: the tile keeps a pulsing red dot.
- [ ] **Bookmarks**: with Dogear installed and some bookmarks pinned, the panel shows Pinned and Recent, plus search. Click one to open it in the browser. Without Dogear, the panel explains what the widget is for.
- [ ] **Currency**: rates load (the footer shows the ECB date). Change from/to, type an amount, swap, copy. Turn Wi-Fi off and reopen: it still converts and says it's showing saved rates. Edit the quick list in Settings › Widgets › Currency.
- [ ] **Calculator**: type `12*(3+4)` and press Return, or use the keypad. The ( ) key opens and closes groups. Click a history line to copy its result.
- [ ] **Bluetooth Battery**: with AirPods connected (in or out of the case) or a Magic Mouse/Keyboard/Trackpad, levels appear (AirPods: left, right, case). The refresh button re-reads them. This is best effort: devices that don't report a level don't appear.

**Docks**
- [ ] Docks › Behavior › **Collapse to a small handle**: the dock shrinks to a glass pill. Touch the pill and it expands; move away and it collapses after about ½ s. It stays open while a widget popover or menu is open.
- [ ] Right-click an app tile › **Change Icon** › Use SF Symbol… (try `terminal`), then Symbol Colour › Green, then Choose Image… (any PNG), then Restore Default Icon. The paintbrush in Settings › Docks › Items does the same.
- [ ] Docks › + › **Desktop widget board**: a board of widgets on the wallpaper, behind every window. Show the desktop (F11 or a trackpad spread) and click a widget.

**Window previews** (Settings › General › Window previews)
- [ ] Layout **Compact list**: hovering shows a list of window titles with – and × buttons. **Automatic** switches to the list when an app has more windows than the threshold (set it to 2 to test).
- [ ] Order **By title** vs **Most recent first** (the window you used last comes first).
- [ ] Turn off **Include minimized windows**: minimized windows disappear (needs Accessibility).
- [ ] Turn off **Show previews for hidden apps**, hide an app with ⌘H, and hover it: no preview.
- [ ] Right-click an app tile › **Don't Preview This App's Windows**: no previews for it. It now appears under "Never preview" in General, where − removes it.

### 6b. New in v1.2 (dock behaviour)
**Top dock and the notch** (Settings › Docks › a dock › Position: Screen edge **Top**, *Stay clear…* **off**)
- [ ] On the MacBook's built-in display with alignment **Center**: the dock hangs from the very top. The notch band is solid black and blends into the camera housing, with small curved "ears" at the top corners; icons sit just below the notch line; bottom corners are rounded. No gap above it.
- [ ] **Around the notch › Below the menu bar**: the dock moves down to sit just under the menu bar.
- [ ] Alignment **Left** (dock doesn't reach the notch) or an external display: the dock is flush with the top edge, over the menu bar (the 4 pt "Distance from edge" still applies; set it to 0 for fully flush).
- [ ] Click a widget on the top dock: its popover appears above the dock, not under it. Hover an app: the preview appears above everything. Open a menu-bar menu: it draws over the dock.
- [ ] Turn *Stay clear of the macOS Dock and menu bar* back on: the dock sits below the menu bar as in v1.1.

**Full-screen detection** (Behavior › *Hide when an app is full screen* on)
- [ ] Open the Claude app (or any app whose window fills the display) **not** in full screen: the dock stays visible. Do the same with Chrome maximised (green button ⌥-click / double-click title bar): still visible.
- [ ] Make Safari or Chrome **full screen** (green button or ⌃⌘F): the dock hides on that display only; leave full screen and it comes back within about a second.
- [ ] With a full-screen app on another Space, swipe back to the desktop Space: docks there stay visible.
- [ ] Repeat once with Accessibility **off** (System Settings › Privacy › Accessibility): full screen still hides docks; an app filling the display while the menu bar shows does not.

**Swap with the macOS Dock** (macOS Dock on the bottom edge)
- [ ] Docks › + › **Replace my Dock with widgets**. The macOS Dock restarts with auto-hide on, and the widget dock sits centred in its place.
- [ ] Push the pointer to the bottom edge under the dock: the widget dock slides down and the macOS Dock rises. Use the Dock, then move the pointer up: the Dock hides and the widget dock slides back up about ½ s later.
- [ ] Drag a file to the macOS Dock while it's up: the widget dock stays away until the drag ends.
- [ ] Turn **Swap with the macOS Dock** off (Behavior tab): macOS Dock auto-hide goes back to how it was. Turn it on again, then **Quit Harbor** from the menu bar: Dock auto-hide is restored.
- [ ] Crash test: with swap on, run `killall -9 Harbor` in Terminal (the Dock stays auto-hidden), then relaunch Harbor and turn swap off (or delete the dock): auto-hide goes back to your original setting.
- [ ] Menu bar › hide all docks (⌃⌥⌘D) while swapping: macOS Dock auto-hide is restored; show them again and it's turned back on.

**Sliding auto-hide**
- [ ] Behavior › *Automatically hide and show* on a bottom, top, left and right dock: it slides off its edge (no fade) about ½ s after the pointer leaves, and slides back in when you push the pointer to that edge.
- [ ] With an external display arranged next to the edge a side dock slides toward: the dock doesn't flash on the other display.
- [ ] Collapse mode: touching the pill slides the dock out from its edge.

**Scrolling wide dock**
- [ ] Add enough items to a bottom dock that it would be wider than the screen (e.g. Items › Add Item › Copy Apps from macOS Dock twice, or set icon size 100). The dock stops at the screen width minus margins; moving the pointer left and right along it pans the row smoothly, with faded ends when more items lie beyond.
- [ ] While panned, hover an app (magnification and label line up with the icon under the pointer), click it, open a widget popover (anchored to the right tile) and a window preview (above the right icon).
- [ ] Same on a left- or right-edge dock with many items (pans vertically).

### 6d. New: 31 more widgets (56 in total)

Open the Widget Gallery (the **+** tile). There are two new category chips, **Focus & Health** and **Developer**, and every new widget shows Small, Medium and Wide previews.

- [ ] **Time**: Stopwatch (start, lap, reset; the tile keeps counting), Timer (pick 1 min, wait for the chime and notification), Countdown (add a date; the tile shows days to go), Month Calendar (today is highlighted; arrows change month), Moon Phase, Date & Week (copy buttons work).
- [ ] **System**: CPU, Memory, Disk Space, Network Speed and Mac Battery tiles show live numbers that match System Stats. IP Address lists local addresses; **Show Public IP** fetches it only when clicked. Running Apps: click an app to switch, Quit closes it. Keep Awake: the small tile toggles with one click and matches the Quick Toggles button.
- [ ] **Focus & Health**: Breathing (Start; the circle grows on Inhale and shrinks on Exhale), Eye Rest (turn on, set 5 min, wait for the notification), Habits (add, tick today, streak shows 1), Daily Quote (Another, Copy).
- [ ] **Productivity**: Counter (click the small tile to add one; medium has − and +), To-Do (add, tick on the tile, Clear Done), Metronome (Start ticks; the slider changes tempo while running).
- [ ] **Utilities**: Password Generator (length and options regenerate it), QR Code (type a link, scan it with a phone, Copy Image pastes into Preview), Text Tools, Randomizer, Lorem Ipsum.
- [ ] **Developer**: Unix Time (paste a timestamp in seconds or milliseconds), Hash (check "abc" → MD5 `900150983cd24fb0d6963f7d28e17f72`), JSON Formatter (Pretty, Minify, an error line for bad JSON), Number Base (255 decimal → FF), Encode / Decode (Base64 and URL round-trip).
- [ ] Quit and relaunch: countdowns, habits, counters and to-dos are kept.

### 6c. New in v1.2: widget redesign
Tip: Docks › Appearance › Tile size 56–64 makes the dense tiles easiest to read.

**Look**
- [ ] Every widget tile is a near-black rounded tile with a thin light border, small grey labels, one accent colour, and no bright coloured squares.
- [ ] Settings › Widgets › Tiles › Tile surface: **Glass** (macOS 26 shows Liquid Glass; older macOS keeps Dark), **Colourful** (the v1.1 look), then back to **Dark**.
- [ ] Clocks tick once a second without the digits jiggling (tabular digits).

**Sizes** (right-click a widget › Size ▸ Small / Medium / Wide)
- [ ] Each size has its own layout, not a stretched copy. Check at least: **System Stats** (CPU ring → CPU+RAM sparklines → full rings + network row), **Calendar** (date → next event with Join button → agenda), **Weather** (temp → hourly strip → five-day), **Clock** (digital → time + world city → four world clocks), **Progress** (dot grid → bigger grid → day/month/year grids).
- [ ] Right-click › Style ▸: Clock **Analog** and **Flip**, Weather **Sunrise & Sunset** (arc with the sun's position), Calendar **Week Strip**, Progress **Month** / **Year**.
- [ ] Settings › Docks › Items: the Size pop-up on a widget row changes the tile in the dock too.
- [ ] Quit and relaunch: sizes and styles are kept. A v1.1 state file still loads (wide widgets become Medium).
- [ ] Put a widget dock on the left or right edge: wide widgets use the small layout in a tall slot (nothing overflows).

**Gallery**
- [ ] The **+** tile at the end of the widget dock opens the gallery above the dock. Also try right-click a widget › Widget Gallery…, and menu bar › Widget Gallery….
- [ ] Type "time" or "batt" in the search field (focused when it opens); the count updates. Click the category chips.
- [ ] Each row shows live Small, Medium and Wide previews (the clock ticks). Click one: it's added to the "Add to" dock and the footer says so. Drag one onto a dock: it lands before the tile you drop on.
- [ ] Esc, the × button and clicking outside all close it.
- [ ] Settings › Widgets › Tiles: turn off the "+" tile; it disappears from the dock.

**Context menus and inline settings**
- [ ] Drink Water › **Set Interval…** opens a small popover above the tile with 15/20/30/45/60 min chips; pick one and **Reset Reminder** restarts the countdown (the medium tile shows "Next in … min").
- [ ] Pomodoro › **Start Focus**, then **Customize…**: Focus ± changes the minutes (when the timer isn't running).
- [ ] Now Playing › Next Track; Quick Toggles › tick Keep Awake; Sound › Output ▸ another device; Calendar › Join (when the next event has a meeting link).
- [ ] Interactive tiles: the toggle buttons, the Pomodoro/Water/Now Playing round buttons, Reminders check circles, Clipboard cards (copy again), Emoji grid (copy), Colour swatches (copy), Currency swap, the Sound slider. Clicking anywhere else on a tile still opens its panel.

### 7. General
- [ ] Settings › General: Open at login (check System Settings › Login Items), auto-hide the macOS Dock, preview options, profiles, shortcuts list, `harbor://` URLs.
- [ ] Quit and relaunch: docks, items, presets and widget data all come back.

---

## Known gaps and risks
- **Unsigned build.** It's ad-hoc signed and not notarised, so permissions may reset per build (see above). A Developer ID + notarisation step is needed before a real release (and a DMG; CI currently produces a zip).
- **Presets restart the Dock** (`killall Dock`), which is the same technique DockFlow uses. Windows minimised into the Dock come back un-minimised on some macOS versions. Automatic switching is rate-limited and never re-applies the active preset.
- **Preset tiles for URLs or folders on the left side** are kept as the raw Dock entries, so they round-trip, but they can't be added from the editor in v1.
- **Drag-to-reorder on the dock** uses SwiftUI drag and drop inside a non-activating panel. If it feels unreliable, reorder in Settings › Docks › Items (drag the list).
- **Badges** depend on the macOS Dock's accessibility labels. Apps that are hidden from the macOS Dock won't report badges.
- **Previews** match a thumbnail to its AX window by title and frame, so focusing can pick the wrong window when two windows share a title and position. Windows on other Spaces or minimised show placeholders (macOS can't capture them).
- **Keyboard widgets** (Notes, Search, Converter…) briefly make Harbor the active app while their panel is open. That's expected.
- **Desktop Icons / Hidden Files** restart Finder, and **Hide Dock** restarts the Dock.
- **Not in v1.1** (see SPEC §7.5): account-connected widgets (Stripe, Shopify, GitHub, Linear, Plausible…), a Photos widget, icon packs, notch layout and reserve-space (private APIs), and Sparkle updates (release pipeline).
- **v1.1 risks:** Voice Memo needs the audio-input entitlement once Harbor is signed with the hardened runtime. Desktop widget mode relies on window levels, which Stage Manager may treat differently. Bluetooth levels depend on what `ioreg` and `system_profiler` report on each macOS version. Screenshots on the Desktop need Desktop folder access (macOS asks once).
- **v1.2 risks:** the full-screen check without Accessibility relies on seeing the menu bar's or status items' windows in the window list; with "Automatically hide and show the menu bar" set to Always, an app filling the display counts as full screen. Swap mode's Dock region without Accessibility is estimated from the Dock's icon size across the whole display width. The notch-hang band is drawn in Harbor's window above the menu bar, so menu-bar items under a wide hanging dock are covered (use *Below the menu bar*, or a narrower dock, if that matters).

- **v1.2 risks:** buttons and the volume slider inside tiles share the tile with drag-to-reorder; if a drag starts instead of a click, reorder from Settings. The gallery panel takes keyboard focus without activating Harbor (non-activating panel); if typing in its search field doesn't work, click the field once.
- Built and CI-compiled on Linux without running it on a Mac, so the first real run is Milan's morning test. UI spacing may need polish.
