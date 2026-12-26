# LagoonDock

Extra docks on every display, a library of live widgets (all local, except the optional GitHub widget), and instant macOS Dock presets, all in one menu-bar app by Inertia Projects.

- **Product spec, research and scope:** [SPEC.md](SPEC.md)
- **Bundle ID:** `com.inertiaprojects.lagoondock`. Requires macOS 14 Sonoma or later. Direct download (no sandbox).
- **Version:** 1.24.1 (build 32). v1.24 lists your chats in Claude's cloud in the Agents panel (turned on there): the ones running, the ones that ask, and when they finish. It asks Claude Code itself, through one session without a window. v1.23 tells you about Claude chats LagoonDock did not start: the spider comes out when one asks or finishes, for chats in Claude Code on this Mac and, by noticing the Claude app's notifications, for chats in the cloud. v1.22 makes the Agents panel as tall as what is in it. v1.21 lets Agents start a task on a GitHub repository in Claude's cloud (it opens claude.ai/code filled in), helps when a sign-in has run out, and makes panels on glass docks readable over a busy desktop. v1.20 adds the Style Maker (Settings): describe a widget style and the Claude Code on your Mac designs it; LagoonDock reads the answer as a drawing, checks it and offers it beside the widget's own styles (21 widgets). v1.19 makes the Agents widget a spider in an air bubble: it comes out onto the dock while an agent works, stops when one needs you and goes home when the task is done. v1.18 puts a small pixel spider in the menu bar that follows your agents. v1.17 adds Agents: type a task in the dock and the Claude Code or Codex already on your Mac runs it in the folder you choose; watch it, answer its questions, reply and stop it from the panel. v1.16 adds six looks (Sea Chart, Boat Deck, Record Sleeve, Reef, Weatherglass, Pixel Pier), and lets a look choose widget styles you have not chosen yourself, and gives thirty widgets a choice of styles (Big Number, Fill, Dial, Cells and more). v1.15 lays out Settings again: a grouped menu with search, your dock in view at the top, and a page for each widget. v1.14 lets you pull a widget out of the dock and keep it on the desktop: it comes out like out of water (Settings › General turns the effect off). v1.13 adds Apple's glass (Clear, Frosted, Tinted) for docks, widgets and panels, and docks that follow Light and Dark Mode. v1.12 puts a theme on every dock (with Undo), lists every GitHub pull request and issue with search and filters, and only offers widget styles that work at the chosen size. v1.11 adds ten more looks (twenty in all), moving light on the watery and lit ones, and new styles for the clock, calendar, weather, timer, music, notes, battery and system widgets. v1.10 adds looks (colours, text, accent, type, surface and glow chosen together), object drawings for all 91 widgets, island and no-bar docks, and trying a look by pointing at it. v1.9 renames Harbor to LagoonDock; the first launch copies Harbor's settings. v1.8 Trash, folders, big windows, colours and toolbar: [SPEC.md §15](SPEC.md#15-v18-dock-basics-colours-and-toolbar-version-180-build-10). v1.7 liquid panels: [SPEC.md §14](SPEC.md#14-v17-liquid-panels-version-170-build-8). v1.6 hover panels and Quick Add: [SPEC.md §13](SPEC.md#13-v16-hover-panels-and-quick-add-version-160-build-7). v1.5 widgets and icons: [SPEC.md §12](SPEC.md#12-v15-more-widgets-themed-with-harbors-own-icons-version-150-build-6). v1.4 GitHub widget: [SPEC.md §11](SPEC.md#11-v14-github-widget-version-140-build-5). v1.3 design tokens, themes and widget magnification: [SPEC.md §10](SPEC.md#10-v13-design-tokens-version-130-build-4). What changed in v1.1: [SPEC.md §7](SPEC.md#7-v11-version-110-build-2). v1.2 dock behaviour: [SPEC.md §8](SPEC.md#8-v12-dock-behaviour-version-120-build-3).
- **Data:** `~/Library/Application Support/com.inertiaprojects.lagoondock/` (`state.json`, `clipboard.json`, `notes.json`, `shelf.json`, `water.json`, `pomodoro.json`, `colors.json`, `emoji-recent.json`; v1.1 adds `currency-rates.json`, `calculator.json`, `dock-backups/`, `icons/`; v1.4 adds `github-cache.json` and `github-avatar.png`, never the token). Voice memos go to `~/Music/Harbor Memos/`.

## Licences
Sold through Dodo Payments, one-time: 2 Macs $14.99, 4 Macs $24.99, 6 Macs $29.99. No trial; 7-day refunds. Code: `Core/License.swift`, `Settings/LicenseSettingsView.swift`.

- Without a licence there are no docks, presets, shortcuts or automation, and nothing is watched. Putting the original macOS Dock back always works.
- A key is checked about every 30 days and keeps working offline for 30 more. Refunded or disabled keys lock at the next check. Keys for Inertia Projects' other apps are refused (the product's name must start with "LagoonDock").
- **Test builds** (`LicenseTesting` in Info.plist, and debug builds) run without a licence and use Dodo's test mode; turn on Settings › Licence › Ask for a licence to try it. **A release must remove `LicenseTesting`.** The signed workflow does that for a rehearsal and a release.
- Live products: `pdt_0NuuAMgll17ev2eafzxxd` (2), `pdt_0NuuAMvwM8xsFgINpGbDc` (4), `pdt_0NuuANBeskEqhaShqtjBc` (6).
- Test-mode products: `pdt_0NuhHZY0XOtZDoiiwLNql` (2), `pdt_0NuhHZfu42WVoNLk6Lbhq` (4), `pdt_0NuhHZnSUctarw0PKUQmu` (6).
- `lagoondock://activate?key=…` fills the key in; the person still presses Activate.

## Build
CI builds a universal binary with `swift build -c release` and wraps it with `scripts/bundle-app.sh Harbor`. A green build is published as the GitHub prerelease **`nightly-Harbor`** (`LagoonDock.zip`). Locally on a Mac:

```sh
cd apps/Harbor && swift build -c release && cd ../.. && scripts/bundle-app.sh Harbor && open dist/LagoonDock.app
```

---

## Morning test checklist

### 0. Install
1. Download `LagoonDock.zip` from the `nightly-Harbor` prerelease, unzip it, and move `LagoonDock.app` to `/Applications`. Use /Applications, not Downloads: login items and permissions are more reliable there.
2. **Right-click › Open** the first time. The build is ad-hoc signed, so Gatekeeper warns.
   If macOS says it is "damaged", run `xattr -dr com.apple.quarantine /Applications/LagoonDock.app`.
3. A dock icon appears in the **menu bar** (LagoonDock has no Dock icon). The **Welcome** window opens.

### 1. Permissions (Welcome window, or menu bar › Permissions & Welcome…)
Grant each one and watch its pill turn green. The window refreshes on its own.

| Permission | Grant it to test |
|---|---|
| Accessibility | window focus/close/minimize from previews, notification badges, paste-on-click in Clipboard |
| Screen Recording | window preview thumbnails (macOS may ask you to quit and reopen LagoonDock) |
| Automation | Now Playing (Music/Spotify) and the Dark Mode toggle. Prompts appear on first use. |
| Calendars / Reminders | Calendar and Reminders widgets |
| Notifications | Pomodoro end and water reminders |
| Microphone (v1.1) | Voice Memo widget; asked on the first recording |
| Open at login | switch in Welcome or General |

> Each new nightly build is a new ad-hoc identity, so macOS may forget Accessibility and Screen Recording. If LagoonDock says a permission is missing but System Settings shows it on, remove LagoonDock from that list with **−** and add it again.

### 2. Docks (priorities 1–2)
- [ ] On first launch, a **"Widgets"** dock sits bottom-left beside the macOS Dock. A second **"Apps"** dock (right edge, vertical) exists but is off. Turn it on from menu bar › Docks › Apps.
- [ ] Hover icons: they **magnify** and show a **name label**.
- [ ] Click an app to launch or switch to it. Right-click it for Show/Hide/Quit, Show in Finder and Remove from Dock.
- [ ] Drag apps, files or folders from Finder **onto the dock** to add them. Drop a file **on an app icon** to open it with that app. Drop on **Trash** to delete it.
- [ ] Click the **Downloads** folder tile to open a pop-up grid. Drag a file out of it.
- [ ] Settings › Docks: create a **floating** dock (+ › Floating dock), then drag it by its rim. Try **Vertical layout**.
- [ ] Settings › Docks › + › **Dock on every display (apps)**: copies your macOS Dock apps into a LagoonDock dock shown on every screen, with running apps (ExtraDock-style). Pair it with General › "Auto-hide the macOS Dock".
- [ ] Drag a tile along the dock to **reorder** it, or onto another LagoonDock dock to move it there. Drop a tile on the **Trash** tile to remove it.
- [ ] Settings › Docks › Position › **Show on: Every display** with an external monitor connected: one dock per screen. Unplug and replug: docks follow. Try **Chosen displays**.
- [ ] Appearance: icon size, Glass/Tinted/**Invisible**, tint colour, the style buttons (Midnight/Frost/Ocean/Sunset), running indicator dot/line.
- [ ] Behavior: **Auto-hide** (push the mouse to that screen edge to reveal it), **Show running apps** (the Apps dock acts as a dock replacement), hide in full screen (open any app full screen: LagoonDock docks vanish).
- [ ] App Group: Items › Add Item › App Group › Add Apps…; click the group tile in the dock.
- [ ] Profiles: menu bar › LagoonDock Profiles › switch between "Widgets only" and "Everything". **⌃⌥⌘P** cycles. **⌃⌥⌘D** hides or shows all docks.
- [ ] Badges: with Accessibility on, an app showing a red badge in the macOS Dock (Mail/Messages) also shows it in LagoonDock.

### 3. macOS Dock presets (priority 3)
- [ ] Settings › macOS Dock Presets shows **"Original Dock (backup)"**, captured at first launch.
- [ ] Rearrange the real Dock, then press **+** to save it as "Coding". Change the Dock again and save "Meetings".
- [ ] Menu bar › click a preset (or **⌃⌥⌘1/2/3**): the Dock restarts with that layout. **⌃⌥⌘0** restores the backup.
- [ ] Edit a preset: remove/reorder apps, **Add Spacer**, Add Apps…, "Apply these Dock settings too" (auto-hide/size/position), "Open apps" on apply, wallpaper, LagoonDock profile.
- [ ] Settings › Automation › Add Rule: "When an app launches" + Xcode (or any app) → preset "Coding". Launch the app and the Dock switches once.
- [ ] Shortcuts app: an "Open URL" action with `lagoondock://preset?name=Coding` switches the preset. It can be attached to a Focus automation.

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
- [ ] **Drink Water**: see 6d (v1.3: click the tile to log a glass; the panel is under right-click).
- [ ] **Color Picker**: Pick, then click anywhere on screen. The HEX is copied; click RGB/HSL/SwiftUI to copy those.
- [ ] **Converter**, **Emoji** (search "heart"), **Downloads** (allow folder access), **Search** (type an app name, then Return).
- [ ] **Weather**: search a city in the panel (or Settings › Widgets), °C/°F.

### 6. New in v1.1
Add the new widgets from Settings › Docks › Items › Add Widget, or from Settings › Widgets (the + on each card).

**Robustness (please try to break these)**
- [ ] Switch presets quickly with ⌃⌥⌘1, ⌃⌥⌘2, ⌃⌥⌘1. The Dock should restart at most about once every 1.5 s and end on the last preset.
- [ ] Menu bar › **Undo Last Dock Switch** (or ↶ in Settings › macOS Dock Presets) puts back the Dock as it was before the last switch. Undo again to go one more step back.
- [ ] Edit a preset, remove every app, and apply it. LagoonDock asks first. Rules never apply an empty preset.
- [ ] Right-click a tile on an **auto-hide** dock and wait with the menu open. The dock must stay visible, and no window preview should appear over the menu.
- [ ] Hover Safari or Finder with several windows, move **slowly** up into the previews (they must stay open), then click a card. **That exact window** must come to the front, including when two windows have the same title.
- [ ] Click a card for a minimized window: it un-minimizes and comes to the front.

**Widgets**
- [ ] **Screenshots**: take one with ⇧⌘4. Within about 10 s it appears in the tile and the panel. Click a thumbnail for Quick Look (← → to browse), double-click to open it, drag one into Mail or Messages, and right-click › Copy Image, then paste. If you changed the save location in ⇧⌘5 › Options, LagoonDock follows it. Allow Desktop access when macOS asks.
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
- [ ] Turn **Swap with the macOS Dock** off (Behavior tab): macOS Dock auto-hide goes back to how it was. Turn it on again, then **Quit LagoonDock** from the menu bar: Dock auto-hide is restored.
- [ ] Crash test: with swap on, run `killall -9 LagoonDock` in Terminal (the Dock stays auto-hidden), then relaunch LagoonDock and turn swap off (or delete the dock): auto-hide goes back to your original setting.
- [ ] Menu bar › hide all docks (⌃⌥⌘D) while swapping: macOS Dock auto-hide is restored; show them again and it's turned back on.

**Sliding auto-hide**
- [ ] Behavior › *Automatically hide and show* on a bottom, top, left and right dock: it slides off its edge (no fade) about ½ s after the pointer leaves, and slides back in when you push the pointer to that edge.
- [ ] With an external display arranged next to the edge a side dock slides toward: the dock doesn't flash on the other display.
- [ ] Collapse mode: touching the pill slides the dock out from its edge.

**Scrolling wide dock**
- [ ] Add enough items to a bottom dock that it would be wider than the screen (e.g. Items › Add Item › Copy Apps from macOS Dock twice, or set icon size 100). The dock stops at the screen width minus margins; moving the pointer left and right along it pans the row smoothly, with faded ends when more items lie beyond.
- [ ] While panned, hover an app (magnification and label line up with the icon under the pointer), click it, open a widget popover (anchored to the right tile) and a window preview (above the right icon).
- [ ] Same on a left- or right-edge dock with many items (pans vertically).

### 6h. New in v1.7: liquid panels

- [ ] Point at a widget: the dock's surface swells, rises as a rounded drop and settles into the panel. The panel's base curves into the dock with no gap or line between them.
- [ ] Move along the dock: the panel stretches towards the next widget and its far side follows. Move away, or away and quickly back: it is drawn into the dock, or turns round without jumping.
- [ ] It wobbles: the top overshoots and settles, the sides bulge and draw in, the panel leans and sloshes when it moves sideways, and small ripples run along the dock when a panel rises or sinks.
- [ ] Tiles stay visible and clickable while a panel is open, on every theme and on bottom, left, right and top docks.
- [ ] With **Reduce Motion** on, panels fade in place. With an invisible dock background they float beside the dock.

### 6g. New in v1.6: hover panels and Quick Add

- [ ] Rest the pointer on a widget: after about 0.3 s its panel grows out of the tile. Move along the dock: the panel reshapes into each widget. Move up into the panel: it stays open. Move away: it shrinks back into the tile.
- [ ] Click a widget: the panel stays when the pointer leaves. Click it again, click elsewhere, or press Esc to close it. Try it on bottom, left, right and top docks, and on a second display.
- [ ] Windows and desktop icons beside an open panel can still be clicked.
- [ ] Sliders, menus and text fields inside a hover panel don't make it close while you use them.
- [ ] **Settings › General › Widget panels**: change the delay; switch it off and clicks open popovers as before.
- [ ] **Quick Add** (add it from the gallery, or use the field in Calendar): `Lunch with Sam Friday 1-2pm` shows the right day and time; Return saves it to Calendar; **Undo** removes it. `Remind me to stretch in 20 minutes` lands in Reminders. ⌃⌥⌘A opens it.
- [ ] **Now Playing** with Music and with Spotify: the position moves, dragging it seeks, volume, shuffle and repeat match the player.
- [ ] **Weather**: six facts for today; sunrise and sunset are in the city's own time.

### 6f. New in v1.5: 62 more widgets (90 in total) and new icons

Open the Widget Gallery (the **+** tile). There is a new category chip, **Focus & Health**, and every new widget shows Small, Medium and Wide previews.

- [ ] **Time**: Timer (pick 1 min, wait for the chime and notification), Countdown (add a date; the tile shows days to go), Month Calendar (today is highlighted; arrows change month), Moon Phase, Date & Week (copy buttons work).
- [ ] **System**: CPU, Memory, Disk Space, Network Speed and Mac Battery tiles show live numbers that match System Stats. IP Address lists local addresses; **Show Public IP** fetches it only when clicked. Running Apps: click an app to switch, Quit closes it. Keep Awake: the small tile toggles with one click and matches the Quick Toggles button.
- [ ] **Focus & Health**: Breathing (Start; the circle grows on Inhale and shrinks on Exhale), Eye Rest (turn on, set 5 min, wait for the notification), Habits (add, tick today, streak shows 1), Daily Quote (Another, Copy).
- [ ] **Productivity**: Counter (click the small tile to add one; medium has − and +), To-Do (add, tick on the tile, Clear Done), Metronome (Start ticks; the slider changes tempo while running).
- [ ] **Utilities**: Password Generator (length and options regenerate it), QR Code (type a link, scan it with a phone, Copy Image pastes into Preview), Text Tools, Randomizer, Lorem Ipsum.
- [ ] **Developer**: Unix Time (paste a timestamp in seconds or milliseconds), Hash (check "abc" → MD5 `900150983cd24fb0d6963f7d28e17f72`), JSON Formatter (Pretty, Minify, an error line for bad JSON), Number Base (255 decimal → FF), Encode / Decode (Base64 and URL round-trip).
- [ ] **Icons**: Clipboard, Shelf and every other widget show LagoonDock's own icons on tiles, in popover headers, in the gallery and in Settings › Docks › Add Widget. They are crisp at small and large tile sizes.
- [ ] **Theme**: switch through all six themes in Settings › Widgets. The new tiles follow each one, and all text stays readable.
- [ ] **Second batch, time**: Time Tracker (play one project, start another; only one runs), Alarm (set one a minute ahead; it rings until Stop), Date Calculator, Meeting Planner (add Berlin, drag the slider).
- [ ] **Second batch, productivity and health**: Snippets (click on the medium tile, paste elsewhere), Goals, Journal, Flashcards, Expenses, Mood, Sleep Calculator, Fasting Timer, Intervals (sounds between phases), Caffeine.
- [ ] **Second batch, system, media, files**: Drives (eject a USB stick), This Mac, Top Processes (compare with Activity Monitor), Photo Frame (choose a folder; the photo fills the tile), Ambient Noise (all three colours, volume), Recent Files, Folder Peek (drag a file out), Quick Links.
- [ ] **Second batch, tools**: Tip & Split (100 at 15% for 2 → 57.50 each), Loan (250,000 at 5% for 25 years → about 1,461.48 a month), Decider, Aspect Ratio (1920 × 1080 → 16:9), Contrast (#000000 on #FFFFFF → 21), Gradient, Regex, JWT, HTTP Status, Unicode.
- [ ] Quit and relaunch: countdowns, habits, counters, to-dos and everything added in the second batch are kept.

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

### 6d. New in v1.3 (design tokens, themes, magnification)
Existing docks whose appearance you never changed move to **Background: Match Theme** once, on first launch of v1.3. Docks you restyled keep their look (Docks › Appearance › Background › Match Theme opts them in).

**The spec's four checks**
- [ ] **No layout shift.** Put Clock (with seconds: right-click › Show Seconds, medium size), Pomodoro (running), Stopwatch (running) and System Stats on one dock and watch for a minute: digits change in place and nothing to their right moves. Timers read `00:00` style (two-digit minutes).
- [ ] **Popovers stay anchored.** Click a widget: its popover's arrow points at that tile. Press **Esc**: it closes. Open it again and click on the desktop or another app: it closes. Repeat with right-click › Customize….
- [ ] **Search and category filter.** Open the Widget Gallery (the + tile). It lists 90 widgets (28 before v1.5). Type `stop` (Stopwatch), `stock` (Stocks), `battery` (Bluetooth Battery and System Stats). Pick a category chip, then type: the two filters combine, and the count next to "Widgets" follows.
- [ ] **Contrast over water.** Log 4 of 8 glasses on Drink Water: the number and the line under it stay easy to read both above and below the waterline, in every theme. In Contrast (white tile) and Clear Glass the label is dark navy; elsewhere it is pale blue.

**Look and motion (Dark Glass, the default)**
- [ ] Dock: dark translucent glass, 22 pt corners, thin light border. Tiles: near-black gradient, 16 pt continuous corners. Popovers and the gallery: solid `#16171B` with a hairline border.
- [ ] Press any tile or a button inside a tile and hold: it shrinks slightly (0.97) and springs back on release. Drag-to-reorder still works.
- [ ] Rings (System Stats, Sound, Pomodoro) glide to new values over about 0.7 s instead of jumping.
- [ ] Right-click a widget › **Tile Background** off: the plate disappears, the content stays. Do it on Drink Water: the water is still clipped to the rounded tile shape. Customize… has the same switch.
- [ ] System Settings › Accessibility › Display › **Reduce Motion** on: the water is a still surface with no bubbles, level changes are instant, rings jump, the Voice Memo waveform stays flat, and widgets don't magnify (the hovered one gets a soft highlight).

**Drink Water**
- [ ] The tile is a glass: two wave layers drift at different speeds, a thin bright line rides the crest, small bubbles rise. Waves stay small (3–5 pt).
- [ ] **Click the tile**: one glass is logged, the label bounces, and the level rises smoothly (about 0.7 s). At the goal the tile is full and reads "Goal reached" (medium and wide).
- [ ] Right-click › **Reminders & Goal…**: the big glass (click it to log), daily goal − / +, interval presets **15m 20m 30m 45m 1h**, a stepper (5-minute steps, 15–60), Reminders on, and **Reset today** (the glass empties).
- [ ] Right-click › Set Interval… opens the small Customize popover with the same presets, a stepper and Reset Today.

**New widgets and styles**
- [ ] **Stopwatch**: add it from the gallery. Medium / wide have start-stop (and reset, lap) buttons on the tile; the panel has Start / Stop, Lap / Reset and the lap list. Close the panel: it keeps counting. It resets when LagoonDock quits.
- [ ] **System Stats › Style**: Overview (as before), CPU, RAM, Storage, Battery, Network. Small shows a ring (Network: a sparkline with the download rate); medium shows the value with a sparkline (CPU, RAM, Network) or a ring with one line of detail (Storage: free space; Battery: charging or not).
- [ ] **Stocks**: the tile says "Add symbols". Click it, add `AAPL`: the tile shows the symbol with **No data source**. Type a price and press Return a few times: the tile shows the last price, the change between the last two entries, and a sparkline of what you entered. The panel states plainly that LagoonDock fetches no quotes.

**Themes (Settings › Widgets › Theme)**
- [ ] Each theme card shows a small live preview. Clicking one restyles every tile at once, plus popovers, the gallery and every dock set to Match Theme.
- [ ] **Dark Glass**: as described above.
- [ ] **Contrast**: tiles alternate white and black along the dock; rings and highlights are orange on white tiles and lime on black ones; the dock is a light translucent grey; popovers and the gallery turn light.
- [ ] **Frosted Blue**: every tile is one blue with a white border; text and rings are white; active buttons are white pills with blue glyphs. Small tiles are solid blue; medium and wide tiles have a thin frosted-white lip along the top edge. No white text sits on the white lip.
- [ ] **Clear Glass**: tiles are light panes with dark text, dark rings and thin symbols; the active button or chip is lime with dark text; the dock is a light glass. On macOS 26 the panes are Liquid Glass.
- [ ] **Legacy looks** (disclosure under the cards): Smoked Glass (v1.2) and Colourful (v1.1) still work.
- [ ] In each theme, check Drink Water, Pomodoro (medium), System Stats (wide), Calendar (week strip), Quick Toggles and Weather: text is readable and no control disappears into the tile.

**Never under the macOS Dock**
- [ ] macOS Dock at the bottom with **auto-hide off**; a bottom LagoonDock dock, alignment **Center**: the LagoonDock dock sits just **above** the macOS Dock, not behind it, even with "Stay clear of the macOS Dock and menu bar" off. Turn Dock auto-hide **on** (System Settings › Desktop & Dock): within a second or two the LagoonDock dock moves down to the screen edge. Turn it off again: it moves back up.
- [ ] Change the macOS Dock's size or magnification: the LagoonDock dock follows within a couple of seconds.
- [ ] Docks › Position › **When the macOS Dock is visible**: *Sit beside it* (with Accessibility on, a short dock moves left or right of the Dock on the bottom edge; without room it sits above), *Allow overlap* (the old behaviour).
- [ ] Move the macOS Dock to the left or right with a LagoonDock dock on that edge: the LagoonDock dock sits beside it, further into the screen.
- [ ] A dock with **Swap with the macOS Dock** is unaffected.

**Widget magnification**
- [ ] Move the pointer slowly along a dock of widgets: the tile under the pointer grows (about 1.15×) upward from the dock's edge, its neighbours grow a little, the rest slide apart to make room, and the dock's background lengthens with them. Motion is smooth, with no stepping or jitter, and text stays sharp while it grows.
- [ ] Buttons and sliders inside a magnified tile work where they are drawn. Press and hold a magnified tile: it still dips to 0.97.
- [ ] Open a widget's popover, a right-click menu, or start dragging a tile: tiles return to normal size while it is active. The popover's arrow points at the tile.
- [ ] Docks › Appearance › **Widget magnification**: 1.00× turns it off, 1.30× is the maximum. App icons keep their own Magnification slider.
- [ ] A dock too long for the screen still pans with the pointer while tiles magnify.

### 6e. New in v1.4: GitHub widget

**What is sent, and where the token lives.** The GitHub widget is LagoonDock's only account-connected widget, and it is off until you connect it. LagoonDock then sends requests **only to GitHub**: to `https://api.github.com` (or the GitHub Enterprise URL you enter) with your own token as a Bearer header, and to the avatar address GitHub returns (without the token). Nothing goes to Inertia Projects or anyone else, and redirects to another host are refused. The token is stored **only in the macOS Keychain** (login keychain, service `com.inertiaprojects.lagoondock.github`); it is never written to `state.json`, `github-cache.json`, logs or an export. `state.json` keeps only your login, the server URL and whether a token exists. Disconnect deletes the Keychain item and the cached data.

**Token permissions (read-only).**
- *Classic token (recommended, the only kind that can read notifications):* scopes `repo`, `read:user`, `notifications`.
- *Fine-grained token:* Repository access = the repositories to include (or All repositories); Repository permissions › **Pull requests: Read**, **Issues: Read**, **Metadata: Read**; optional **Commit statuses: Read** for the CI dots. GitHub does not let fine-grained tokens read notifications, so the unread count shows "–".

**Connect with a token**
- [ ] Add **GitHub** from the Widget Gallery: there is a new **Developer** category chip, and searching `git` finds it. Before connecting, the gallery previews show sample data and the dock tile says **Connect**.
- [ ] Click the tile: the panel shows the sign-in form. **Create a token…** opens `https://github.com/settings/personal-access-tokens/new` in the browser. The note under the field lists the permissions above.
- [ ] Paste a token and press **Connect**. The panel switches to your avatar, name and @login, a contribution grid with "n contributions in the last year", today / this week / streak / longest streak, and the sections **Needs your review**, **Your pull requests**, **Assigned issues**, then a **Notifications** row. macOS does not ask for anything at this point.
- [ ] Open **Keychain Access** › login › search `harbor`: one item, "LagoonDock: GitHub token". Search `state.json` and `github-cache.json` in the data folder for the first characters of your token: no match.
- [ ] Click a pull request or issue row: it opens in the browser and the panel closes. The coloured dot is its CI state (green passed, red failed, amber running, grey none). **Open all** and the Notifications row open the matching GitHub pages.
- [ ] Press the refresh button: a spinner, then "Updated just now". Leave the tile in the dock for 5+ minutes: the time resets by itself.
- [ ] Settings › Widgets › **GitHub** shows the same account (avatar, @login, Disconnect, Refresh). Settings › Permissions has a **GitHub** row under *Accounts* that says "Connected · @you"; its Account… button jumps to the GitHub section.
- [ ] Quit and relaunch (same build): the tile shows the saved data at once, then refreshes. After installing a **new build**, macOS may ask to let LagoonDock use the Keychain item: choose Always Allow (test builds are unsigned, so each build is a new identity).

**Username-only mode**
- [ ] Disconnect. In the form's "Or start without a token", type a username and press **Show Public Data**: the panel shows the avatar, "@name · public data only", a five-week grid of public activity, public repository and follower counts, and what a token would add. A name that does not exist says so.
- [ ] Tiles in the Contributions style work; Pull Requests and Notifications styles say **Needs a token**. The Permissions row says "Public data only".

**Sizes and styles** (right-click › Size, Style)
- [ ] **Contributions, Small**: today's count, "today", and a row of 7 dots for the last 7 days.
- [ ] **Contributions, Medium**: "n day streak" over a grid of about 16 weeks.
- [ ] **Contributions, Wide** (4 tiles): a grid of about 26 weeks and three counts: To review, My PRs, Notifs.
- [ ] **Pull Requests**: Small = the number waiting for your review; Medium = that number with the top two titles and their CI dots; Wide = To review, My PRs, Issues.
- [ ] **Notifications**: Small / Medium = unread count with a bell; Wide = Unread, To review, My PRs. With a fine-grained token the count is "–" with "classic token".
- [ ] Switch through all four themes: the grid uses the theme's accent in four strengths (indigo on Dark Glass, orange or lime on Contrast, white on Frosted Blue, dark on Clear Glass) and the empty days stay visible. Right-click › Customize… › **GitHub green grid** switches to green; turn it off again.
- [ ] Numbers do not make the tile jump when they change (tabular digits).

**Right-click menu**
- [ ] Show GitHub Panel, **Open GitHub** (your profile), **Open Notifications**, **Refresh**, Size ▸, Style ▸, Tile Background, Customize…, **Account…** (opens Settings › Widgets with GitHub first), Widget Gallery….

**Bad token, offline, rate limit, disconnect**
- [ ] **Bad token at sign-in**: paste `abc` and press Connect: "GitHub rejected that token (401)…" and nothing is saved.
- [ ] **Token revoked later**: connect, then delete the token on github.com and press Refresh: the tile says **Token invalid**, and the panel explains and offers Account…. The cached data stays visible in the panel.
- [ ] **Offline**: turn Wi-Fi off and press Refresh: the tile keeps its data with a small amber dot, and the panel says "Offline. Showing the last saved data." with the last-updated time. Wi-Fi back on, Refresh: the dot goes.
- [ ] **Rate limit** (hard to trigger with a token; in username-only mode, press Refresh many times within an hour): the panel says "Rate limited by GitHub. LagoonDock will try again after hh:mm", and Refresh makes no request until then.
- [ ] **Disconnect** (panel › person button › Disconnect, or Settings): the Keychain item is gone, `github-cache.json` and `github-avatar.png` are deleted, and the tile says **Connect** again.
- [ ] **GitHub Enterprise (optional)**: while disconnected, open the disclosure, enter `https://HOSTNAME/api/v3`, Save, then connect with a token from that server. `http://` URLs are refused.

### 6i. New in v1.8: Trash, folders, big windows, colours, toolbar
- [ ] **Trash panel**: add Trash to a dock and click it. Without Full Disk Access it explains what to allow; with it, it lists what's in the Trash. **Put Back** returns a file to where it was, and never overwrites one with the same name. **Empty** asks first, then goes through Finder (allow LagoonDock to control Finder once).
- [ ] **Running apps in one icon**: Settings › Docks › Behavior › Running apps › one folder. Click it: every open app, with a quit button each and Quit All (asks first).
- [ ] **Minimised windows** (needs Accessibility): turn on "Show minimised windows", minimise a window: it appears in the dock with its app's icon. Click brings it back; right-click closes it.
- [ ] **Quick Look in folders**: open a folder panel, point at a file, press Space or the eye button.
- [ ] **Files onto apps inside groups**: drag a file from Finder over a group and wait half a second: the group opens; drop on an app to open the file with it. Dropping on the group itself opens the group to pick an app; it no longer adds the file to the dock.
- [ ] **Big windows**: Behavior › "When a window fills the screen". Try *Hide* with a maximised (not full screen) window, then *Shrink* (needs Accessibility).
- [ ] **Looks tab**: try a palette, one from a photo, one from your wallpaper, a ready-made dock (your apps must stay), then Undo.
- [ ] **Pictures**: Appearance › Style › Picture for the dock; Widget background › Picture for the widgets.
- [ ] **Toolbar**: Items › Add › Toolbar, then click its tile. Check volume, mute, brightness, keyboard light, Night Shift, True Tone, playback, lock screen, and the front app's commands (need Accessibility). The "…" button chooses which controls show.

### 7. General
- [ ] Settings › General: Open at login (check System Settings › Login Items), auto-hide the macOS Dock, preview options, profiles, shortcuts list, `lagoondock://` URLs.
- [ ] Quit and relaunch: docks, items, presets and widget data all come back.

---

## Known gaps and risks
- **v1.8 risks:** only checked in CI, on a Mac without Accessibility, a real display or a keyboard backlight. Most likely to need fixing: brightness, keyboard light, Night Shift and True Tone (no public API; LagoonDock calls system frameworks by name and hides a control that isn't there); shrinking windows of apps with a minimum size (the dock hides for those after three tries); front-app commands in apps that changed their shortcuts; the Trash list on other drives (only the home Trash is listed).
- **v1.4 risks (GitHub widget):** it compiles on CI but has never run on a Mac, and no GitHub API call has been made from it. Most likely to need fixing: the Keychain on unsigned builds (each new build is a new identity, so macOS asks again to read the item, and a refused prompt reads as "couldn't read its token"); fine-grained tokens (GitHub decides which GraphQL fields and searches they can see; notifications never work with them); the contribution calendar's "today" when the Mac's date is ahead of GitHub's (shows 0 until GitHub's day catches up); username-only mode, which counts public events rather than real contributions and is limited to 60 requests an hour per IP address; the grid's density on small tiles (about 5 pt cells on a 56 pt tile); Enterprise Server, which is untested. The Settings › Widgets page shows the GitHub section first only when opened through Account….
- **v1.3 risks:** nothing in v1.3 has run on a Mac yet. Most likely to need tuning: the look of each theme at real sizes (colours are from the catalogue mocks, layouts are the existing ones); widget magnification (spring feel, the amount of room around the dock, behaviour in vertical docks and notch-hang docks); the tinted popover frame (it colours AppKit's popover frame view directly); press feedback (sampled 30 times a second, so a very fast click may not show it); the "above the macOS Dock" placement without Accessibility (uses the screen's visible frame, so the whole edge counts as occupied). Clear Glass uses Liquid Glass only on macOS 26; on 14–15 the panes are plain white at 78% over the dock's blur. Stocks has no live quotes by design.
- **Unsigned build.** It's ad-hoc signed and not notarised, so permissions may reset per build (see above). A Developer ID + notarisation step is needed before a real release (and a DMG; CI currently produces a zip).
- **Presets restart the Dock** (`killall Dock`), which is the same technique DockFlow uses. Windows minimised into the Dock come back un-minimised on some macOS versions. Automatic switching is rate-limited and never re-applies the active preset.
- **Preset tiles for URLs or folders on the left side** are kept as the raw Dock entries, so they round-trip, but they can't be added from the editor in v1.
- **Drag-to-reorder on the dock** uses SwiftUI drag and drop inside a non-activating panel. If it feels unreliable, reorder in Settings › Docks › Items (drag the list).
- **Badges** depend on the macOS Dock's accessibility labels. Apps that are hidden from the macOS Dock won't report badges.
- **Previews** match a thumbnail to its AX window by title and frame, so focusing can pick the wrong window when two windows share a title and position. Windows on other Spaces or minimised show placeholders (macOS can't capture them).
- **Keyboard widgets** (Notes, Search, Converter…) briefly make LagoonDock the active app while their panel is open. That's expected.
- **Desktop Icons / Hidden Files** restart Finder, and **Hide Dock** restarts the Dock.
- **Not in v1.1** (see SPEC §7.5): account-connected widgets (Stripe, Shopify, Linear, Plausible…; GitHub arrived in v1.4), a Photos widget, icon packs, notch layout and reserve-space (private APIs), and Sparkle updates (release pipeline).
- **v1.1 risks:** Voice Memo needs the audio-input entitlement once LagoonDock is signed with the hardened runtime. Desktop widget mode relies on window levels, which Stage Manager may treat differently. Bluetooth levels depend on what `ioreg` and `system_profiler` report on each macOS version. Screenshots on the Desktop need Desktop folder access (macOS asks once).
- **v1.2 risks:** the full-screen check without Accessibility relies on seeing the menu bar's or status items' windows in the window list; with "Automatically hide and show the menu bar" set to Always, an app filling the display counts as full screen. Swap mode's Dock region without Accessibility is estimated from the Dock's icon size across the whole display width. The notch-hang band is drawn in LagoonDock's window above the menu bar, so menu-bar items under a wide hanging dock are covered (use *Below the menu bar*, or a narrower dock, if that matters).

- **v1.2 risks:** buttons and the volume slider inside tiles share the tile with drag-to-reorder; if a drag starts instead of a click, reorder from Settings. The gallery panel takes keyboard focus without activating LagoonDock (non-activating panel); if typing in its search field doesn't work, click the field once.
- Built and CI-compiled on Linux without running it on a Mac, so the first real run is Milan's morning test. UI spacing may need polish.
