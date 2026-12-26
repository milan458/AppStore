# LagoonBar — Product Spec (v1, v1.1, v1.2, v1.3)

Called Switchboard up to 1.2.

LagoonBar is a menu-bar action launcher for macOS: you build your own menu bar items, fill them with precise actions (apps, deep links, scripts, Shortcuts, keystrokes, snippets, system toggles, multi-step chains) and trigger them from the bar, a global hotkey, a search panel or a URL.

It is a clean-room competitor to **ExtraBar** (AppitStudio). Everything below was built from public documentation, product pages and launch posts. No ExtraBar binaries, code, icons, names or marketing copy were used.

Distribution: direct download (DMG/zip), **not sandboxed**, macOS 14+.

---

## 1. What ExtraBar does (research)

Sources: ExtraBar docs (extrabar.app/docs/introduction, /actions, /scripts, /organizing, /keyboard, /widgets, /presets, /deeplinks, /launcher), the Product Hunt product page and the maker's "one month later" post, and the MacRumors announcement thread.

**Core idea.** You add apps (and folders) to the menu bar and customize each one's menu with actions and deep links, so a click goes straight to a task. Positioned explicitly against Bartender/Ice: those hide icons; ExtraBar builds actions.

**Organization.** Presets (separate bar setups, e.g. Work/Design) contain apps and folders. Each app has a menu of actions, with dividers and nested "Folder" submenus. Per-item tools: alias, duplicate, move/copy between presets/folders/app menus, change/tint icon, remove. Multi-select mode. One-shot Sort A–Z. Hidden items stay in the preset.

**Display modes.** Menu bar, notch mode, a floating bar (3 sizes), Collapse Mode (all apps behind one icon), and a searchable Launcher (centered panel: searches every item and action across presets, plus apps, System Settings panes, calculator, web search; ⌘K for item actions; 38 themes).

**Actions.**
- Basic: Open, Quit, Force Quit, Show in Finder, Copy Path.
- Windows: New Window (uses the app's File menu via Accessibility), Hide, Show, Close All Windows.
- Open With: open item with app, open file/folder using an app, Open in Terminal.
- Deep Link: URL template with `{placeholders}`; "Detect Parameters"; empty values are prompted at run time. Built-in templates for Zoom, Figma, Spotify, Slack, WhatsApp, Notion, Discord, Teams, VS Code, Obsidian, Linear, Things, Bear, Raycast, 1Password, etc. Paste-a-link parsing for Figma/Zoom/Notion.
- Automation: Run Script (AppleScript, sh/bash/zsh, plus Python/PHP/Node/Ruby/Perl/Lua if installed; inline editor or file; per-argument list; shell environment: default/minimal, zsh login profile, zsh interactive, bash profile; floating output window with live stdout/stderr, exit code, auto-close after 10 s, "Keep Open"). API Call (method, JSON headers, JSON body). Run Shortcut (load & search the user's shortcuts). Keyboard Shortcut (key + modifiers, optional "restore app focus").
- File ops: Duplicate.
- Any action can be copied as an `extrabar://` link and triggered externally.

**Widgets.** Action widget (one-click icon), Folder widget (popover with apps/actions/bookmarks/dividers), Bookmark widget (their Shiori service), DockFlow widget.

**Keyboard.** ⌥⌘B show/hide, ⌥⌘F focus bar for keyboard navigation (number/letter badges, arrows, Enter, Esc), ⌥⌘P floating/menu bar, ⌥⌘N notch, ⌥⇧⌘M collapse. Preset hotkeys: single press, leader-key sequence, multi-press (double-tap ⌥).

**Other.** Auto-save, live bar sync, custom icon colors, custom icon upload, export/import presets as JSON (with real values or placeholders; conflict handling keep both/replace/skip), local AI-assistant (MCP) configuration, no analytics, no required permissions (Accessibility optional), lifetime license.

## 2. Competitor features adopted

| Feature in LagoonBar | Taken from | Why |
|---|---|---|
| Live script items: header line(s) in the bar, `---` separates menu lines, `--` prefixes nest submenus, `| key=value` params (`href`, `bash`, `param0…N`, `terminal`, `refresh`, `color`, `sfimage`, `checked`, `tooltip`, `size`, `disabled`), multiple header lines cycle | **SwiftBar / xbar** plugin format (github.com/swiftbar/SwiftBar README) | The best-loved "status in the menu bar" model; users can paste existing plugin scripts. Interval is set in the UI instead of the filename. |
| `OS_APPEARANCE` env var for live scripts | SwiftBar | Lets scripts pick colors for light/dark. |
| Multi-step action chains with `{output}` passed to later steps | **BetterTouchTool** action sequences; Shortcuts | One menu item can do several things ("Focus mode" = hide others + keep awake + notify). |
| Prompted placeholders `{query}`, defaults `{name=default}`, built-ins `{clipboard}` `{date}` `{time}` `{datetime}` `{uuid}` `{app}` | **Raycast** Quicklinks / **Alfred** dynamic placeholders; ExtraBar deep-link parameters | One generic mechanism for deep links, quicklinks, snippets and HTTP calls. |
| "Ask before running" confirmation | Raycast script commands `needsConfirmation` | Guard destructive actions (Empty Trash, Quit). |
| Output modes: window / notification / copy to clipboard / silent | Raycast script command modes (`fullOutput`, `compact`, `silent`) + ExtraBar output window | Most scripts want a toast or the clipboard, not a window. |
| Global hotkey per action and per menu (Carbon `RegisterEventHotKey`) | BetterTouchTool / Hammerspoon `hs.hotkey` | Hotkeys need no Accessibility permission this way. |
| Search-all-actions panel (⌃⌥Space) | Raycast / Alfred; ExtraBar Launcher | Fast keyboard access to every action across every menu. |
| `lagoonbar://run/<id>` and `lagoonbar://run?name=Title` URLs, "Copy Link" | ExtraBar `extrabar://` links, Raycast deeplinks | Trigger from Raycast, Alfred, Shortcuts, Stream Deck, cron. |
| System toggles (Dark Mode, hidden files, desktop icons, Dock autohide, mute, keep awake, Wi‑Fi, sleep display, lock, screen saver, empty trash, relaunch Finder/Dock) with live ✓ state in the menu | One Switch / Hammerspoon / BTT built-ins | Highly requested "utility" actions with no scripting. |
| Type text snippet (paste + clipboard restore) | Alfred snippets / Raycast snippets | Expand text into any app from a menu or hotkey. |
| HTTP request step | ExtraBar API Call; BTT webhooks | Home automation, webhooks, APIs. |
| Starter templates gallery | Raycast store / SwiftBar plugin repository | New users get value in seconds. |

## 3. UI/UX decisions

- **Editor = three panes**, modeled on the best-rated Mac configuration UIs (Raycast settings, BetterTouchTool, System Settings): sidebar of menu bar items → list of the selected menu's items → inspector for the selected item. Submenus are edited by **drilling in** with a breadcrumb (Finder column feel), which keeps drag-to-reorder reliable at every level.
- **Drag to reorder** menu bar items (sidebar) and menu items (list). "Move To" context menu moves items between submenus and between menu bar items.
- Each bar item has three tabs: **Menu**, **Menu Bar Item** (icon, color, title, click behavior, hotkey) and **Live Output** (script, interval, test run).
- **Actions are a list of steps** (cards with number badges, type switcher, up/down, delete). Single-step actions look like ordinary actions; chains are just more cards.
- **Auto-save** on every change (debounced) and **live bar sync** (menus rebuild on open; status items update within ~150 ms).
- **SF Symbols picker** with a curated grid + free entry of any symbol name; per-item **tint color** (palette-rendered symbols).
- **Scripts editor** is a plain NSTextView with smart quotes/dashes disabled (SwiftUI TextEditor corrupts scripts).
- **Output window** is a floating, non-activating panel with live stdout/stderr (stderr in red), exit code, duration, Stop, Copy, Keep Open, auto-close (default 10 s, configurable).
- **Search panel** is Spotlight/Raycast-style: centered, blurred, non-activating (the app you were in stays frontmost, so keystroke/snippet actions land there), fuzzy matching on title and path, ↑↓ ↩ ⎋.
- **Onboarding**: 3 pages (what it does → optional permissions with live status → launch at login + extra templates). Every permission is optional and explained in context; steps that need Accessibility show an inline "Grant…" hint.
- Accessory app (no Dock icon) except while a LagoonBar window is open.
- A small **LagoonBar control icon** (can be hidden) offers Search, Editor, hidden items, Refresh, Pause Hotkeys, Quit.

## 4. v1 scope (implemented)

- Unlimited menu bar items; icon + optional title + tint; visibility toggle; ⌘-drag positions persist (autosave names).
- Menus with actions, submenus (unlimited depth), section headers, separators, hidden items.
- Click behavior: show menu, or run first action (right/⌥/⌃-click still shows the menu).
- Step types: Open URL/deep link (optionally with a specific app), Open App, Open File/Folder, Open With, Reveal in Finder, Open Folder in Terminal (any terminal app), Shell script (zsh/bash/sh/Python/Node/Ruby/Perl; inline or file; arguments; 3 environments), AppleScript, JXA, Run Shortcut (picker + input + output), HTTP request, Send keyboard shortcut (target app, restore focus), Type text, Copy text, Quit/Force Quit/Hide app (specific or frontmost), Hide others, System toggle (13 settings; toggle/on/off), Notification, Wait.
- Chains with stop-on-failure, failure notifications, `{output}` hand-off, `$SB_OUTPUT`/`$SB_APP`/`$SB_APP_BUNDLE_ID`/`$SB_ACTION` env vars for scripts.
- Placeholders with a single prompt dialog for all questions.
- Global hotkeys per action, per menu (opens it) and for the search panel; recorder control; pause hotkeys.
- Live script items (SwiftBar format subset), interval refresh, header cycling, Refresh menu entry.
- Search panel across all actions.
- URL scheme `lagoonbar://run/<uuid>`, `lagoonbar://run?name=…`, `lagoonbar://search`, `lagoonbar://refresh`, `lagoonbar://open`.
- Import (merge or replace) / export (all or one item) as JSON; configuration in `~/Library/Application Support/com.inertiaprojects.lagoonbar/config.json`; unreadable configs are backed up, never overwritten silently.
- 7 starter templates; first-run defaults (System toggles, Quick Links).
- Launch at login (SMAppService), onboarding, permissions page.

## 5. v1.1 (implemented, version 1.1.0 build 2)

### 5.1 Robustness pass on v1
v1 had never run on a Mac, so the riskiest code was re-read and hardened. Behavior for working setups is unchanged.

| Area | Problem found | Fix |
|---|---|---|
| Script processes | After the process exited, output was read with `readToEnd()`. A background child that inherited stdout (`cmd &`, `open … &`, daemons) kept the pipe open, so the action **hung forever**; for live items the item froze (its "running" flag never cleared). | Read until EOF with a 2 s grace period after exit, then close our ends. |
| Timeouts / Stop | `terminate()` only signalled the direct child (`zsh`), leaving the real work (`sleep`, `curl`, python) running and holding the pipe. | `ProcessTree.terminate`: SIGTERM to the process, its process group (if it leads one) and every descendant (via `sysctl` snapshot), SIGKILL 2 s later. Used by timeouts and the output window's Stop button. |
| stdin | Writing stdin synchronously could block, and a script that exited early raised SIGPIPE, which kills the app. | `signal(SIGPIPE, SIG_IGN)` at launch; stdin written on a background queue with the throwing `write(contentsOf:)`. |
| Output | Unlimited capture; multi-byte UTF-8 split across chunks was dropped. | 8 MB capture cap per stream, 2 M characters shown in the output window (then "[Output truncated]"); lossless UTF-8 decoding. |
| Environment | `TERM`, `HOME`, `USER` can be missing for apps launched by launchd, breaking `tput`/some CLIs. | Defaults: `TERM=dumb`, `HOME`, `USER`. |
| Live scripts | Every keystroke in the live-script editor saved the config, and saving restarted and **ran the half-typed script** (e.g. a partially typed `rm`). | The script is edited as a draft: **Apply & Run** (⌘S) commits it; Revert; it is also committed when leaving the tab. |
| Live `bash=` params | Params were joined unquoted into `zsh -c`. | Params are shell-quoted. |
| Hotkeys | All Carbon hotkeys were unregistered and re-registered on every config change (every keystroke in the editor), leaving brief windows where hotkeys didn't work. | A signature of (identity, key, modifiers) skips re-registration when nothing changed; providers for profiles, display modes and the leader key. |
| Keystroke / Type Text focus | The synthetic keystroke merged with modifiers still held from the triggering hotkey (⌃⌥⌘H + ⌘T = garbage). `activate(options: [])` is often ignored under macOS 14 cooperative activation, so text went to the wrong app. | Wait (≤1.5 s) for ⌘⌥⌃⇧ to be released; `AppTracker.bringToFront` activates (all windows, unhides) and **verifies** the app is frontmost, falling back to Launch Services reopen; the step fails with a clear message instead of typing into the wrong app. "Return to previous app" uses the same path. Clipboard restore after Type Text compares `changeCount` instead of string contents. |
| Status items | Live updates only reached menu bar items; bar icons ignored app/custom images. | Shared `appearance()` used by status items, floating bar and collapsed menu; live-script updates refresh all of them. A bug where an app item with a live script showed "No actions yet" was avoided by merging content flags. |
| Config migration | No version handling. | `Config.currentVersion = 2`. Older files are backed up once as `config-v1-backup.json` before the upgrade; files from a *newer* version are backed up before being overwritten; profile references to deleted items are pruned. Save errors are logged instead of silently ignored. Every new field decodes leniently with v1-compatible defaults. |

### 5.2 New features

| Feature | Where it comes from | Notes |
|---|---|---|
| **Profiles** — named sets of menu bar items, a switch hotkey each, switcher in the LagoonBar menu, the search panel, every item's footer (when the control icon is hidden) and a Profiles page in the editor | ExtraBar presets (docs/presets) | "All Items" = v1 behavior. A HUD confirms each switch. Only the active profile's hotkeys are live — this gives **app-specific hotkeys** for free. |
| **Automatic switching by frontmost app** | Requested by ExtraBar users (Product Hunt comments / maker's "one month later" post); same idea as BetterTouchTool app-specific triggers | Runtime override, never saved; other apps fall back to the manually chosen profile. An app belongs to one profile. |
| **Floating bar** (small/medium/large, drag handle, names optional, position remembered per display) | ExtraBar floating mode (docs/organizing) | Non-activating panel, so the app you work in keeps focus. Re-placed on display changes. |
| **Collapsed mode** — every item becomes a submenu of the LagoonBar icon (live titles included) | ExtraBar Collapse Mode; Bartender/Ice-style decluttering | Good for notched MacBooks. |
| **Keyboard navigation of the bar** (default ⌃⌥K): badges 1–9 then A–Z under each item, ←→/Tab, Return/Space, Esc, auto-cancel after 10 s | ExtraBar "focus bar" (docs/keyboard) | Works for menu bar and floating bar; in collapsed mode it opens the combined menu. |
| **Deep-link library** (~38 templates: Zoom, Slack, Teams, Discord, WhatsApp, Telegram, FaceTime, Messages, Mail, Meet, Figma, Notion, Obsidian, Bear, Drafts, Things, Todoist, OmniFocus, Linear, GitHub, Fantastical, VS Code, Raycast, Terminal ssh, Spotify, Apple Maps, Shortcuts, 1Password) plus 37 System Settings panes | ExtraBar built-in templates; schemes from each vendor's public docs (Zoom URL schemes, Slack deep linking, Teams deep links, Obsidian URI, Bear x-callback-url, Things URL scheme, VS Code "Opening VS Code with URLs", Linear "linear.new", Spotify URIs, Apple Map Links, Shortcuts URL scheme, wa.me) | Where a vendor has no documented scheme (Figma, 1Password) the app's own https link is opened **with the app**. Placeholders are asked at run time; the editor lists them. |
| **Paste a link → detect parameters** for Zoom (`/j/<id>?pwd=`), Figma (`/file|design|board|proto/<key>?node-id=`) and Notion (32-hex page id) | ExtraBar "Detect Parameters" | Any other link: **Make Parameters** turns its query values into `{name=current value}` questions. Also as *Add → Deep Link → From a … Link*. |
| **App-centric items**: an app as a menu bar item with its real icon; Open/Show, New Window, Close All Windows, Hide, Quit (+ optional Force Quit, Show in Finder) above your own actions; "click = open the app" mode | ExtraBar app items and window actions | New Window presses the app's own *New Window* menu item via Accessibility (title match, then the File-menu item bound to plain ⌘N — language independent), falling back to ⌘N. Close All Windows presses each window's close button, falling back to ⌥⌘W. Also available as an **App Command** step in any action. |
| **Leader-key sequences** (e.g. ⌃Space then T) | ExtraBar leader-key presets; Vim/Hammerspoon "modal" hotkeys | Leader is a Carbon hotkey; the follow-up keys are *temporary* Carbon hotkeys, so **no permission** is needed and the key doesn't leak into the app. A HUD lists the available keys. |
| **Double-tap a modifier** (⌘ ⌥ ⌃ ⇧) | ExtraBar multi-press (double ⌥) | Listen-only `CGEventTap` (flagsChanged + keyDown), only while some action uses it, gated on Accessibility (Input Monitoring row offered too). Never blocks events; re-enabled once on timeout, switched off for the session after >3 timeouts/minute with a notification. |
| **Schedule** (time of day + weekdays), **interval**, **on wake**, **on app launch/quit** | Keyboard Maestro / BetterTouchTool triggers; ExtraBar "Later" requests | Checked every 10 s, once per minute; intervals count from launch; wake waits 3 s. These run regardless of profile. |
| **Search panel extras**: installed apps (with real icons), System Settings panes, profiles, calculator (`+ − × ÷ % ^ ()`, ↩ copies) | ExtraBar Launcher; Raycast/Alfred | Extras only appear when you type and rank below your actions. Each extra can be turned off. Calculator is a small recursive-descent parser (no `NSExpression`, which can crash on bad input). |
| **Custom image icons** (PNG/JPEG/PDF/ICNS file or a link, ≤5 MB) for items, actions and submenus; optional monochrome template rendering | ExtraBar custom icon upload | Copied to `Application Support/…/Icons/`. |
| **Syntax highlighting** (keywords, strings, comments, `$variables`, numbers) for shell, Python, Ruby, Perl, JavaScript/JXA, AppleScript | SwiftBar users' most common editor complaint; every code-editing app | Regex based, < 80 k characters, recolored on each edit. |
| **Import a SwiftBar/xbar plugin folder** as live items | SwiftBar plugin folders | Each file runs in place (`scriptFile`), so edits to the files show up. Interval from the `name.5m.sh` file name; name from `<swiftbar.title>`/`<xbar.title>` metadata or the file name. Executable files run directly (their `#!` picks the interpreter). `SWIFTBAR_PLUGIN_PATH` is set for compatibility. |

### 5.3 Decisions
- Default keyboard-navigation hotkey is **⌃⌥K** (ExtraBar uses ⌥⌘F; we avoid copying its bindings and ⌥⌘F is "Find in…" in many apps). Bundle-wide shortcuts are kept apart: Savelark uses ⌃⌥B (launcher) and ⌃⌥D (quick save), Harbor ⌃⌥⌘D, ⌃⌥⌘P and ⌃⌥⌘0–9. Early 1.1 nightlies defaulted to ⌃⌥B; `ConfigStore.migrate` moves a stored ⌃⌥B to ⌃⌥K unless `focusBarHotkeyUserSet` is true (set when the user records or clears the shortcut in Settings). No defaults for floating/collapse toggles or the leader key (⌃Space switches input sources on many Macs).
- Profiles hold **references** to items, so one item can be in several profiles and editing it once updates every profile.
- Leader keys/double-taps follow the active profile like hotkeys; schedules, wake and app triggers always run (they're automation, not shortcuts).
- The search panel keeps searching **all** profiles' actions (same as v1).
- App commands never target LagoonBar itself.

## 6. v1.2 (implemented, version 1.2.0 build 3)

Everything that reads personal data or lets something in is off until the user turns it on.

| Feature | How it works | Decisions |
|---|---|---|
| **Action packs** (Developer, Designer, Meetings; Writing Help where AI runs) | `ActionPacks.swift`; onboarding page 3 and *Packs & Templates* | A pack adds the menus that aren't there yet (by name) and shows them in the active profile. Built on the existing templates. |
| **Next meeting** | EventKit, own status item, refreshed on calendar changes and every minute | Hidden when nothing is coming up. Links are recognized by host *and* path (Zoom, Meet, Teams, Webex, GoTo, Whereby, Jitsi, FaceTime, Slack, Chime, RingCentral), unwrapping Outlook and Google redirect links. A running meeting gives way to the next one after 15 minutes, or 5 minutes before the next starts. Click joins from 10 minutes before. Declined, canceled and all-day events are skipped. |
| **Clipboard history** | Polls `changeCount`; `clipboard-history.json` (0600) | Text only. The decision is made from type names, so private content is never read: concealed, transient and auto-generated markers, and excluded apps (common password managers by default). Never in config, export, sync or the assistant server. |
| **Window layouts** | Accessibility; `layouts.json` | Layouts are addressed by **name**, so a synced action restores each Mac's own layout. Windows match by title, then order. Missing display → same proportions on the main display, always fully on screen. |
| **Triggers**: Wi-Fi joined/left, file or folder changed, display connected/disconnected | `NWPathMonitor` + CoreWLAN (settled 3 s, checked every 20 s); FSEvents; screen-parameter notifications (settled 2 s) | macOS gives the Wi-Fi *name* only with Location permission, so “any network” works without it and named triggers explain why they ask. CoreWLAN's own events want an extra entitlement and aren't used. An action's own file changes don't restart it. Scripts get `$SB_TRIGGER` and `$SB_TRIGGER_VALUE`. |
| **AI text** | FoundationModels (macOS 26, Apple Intelligence) | Reads the selection through Accessibility, else ⌘C with the clipboard put back. Not offered where the model can't run. Longer than 6 000 characters is refused, never cut. If the selection changed while the model worked, the result is copied instead of pasted. Password fields are refused. |
| **Assistant server (MCP)** | `127.0.0.1` only, bearer key (`assistant-key`, 0600), plus `LagoonBar --mcp-stdio` for assistants that start servers themselves | See 6.1. |
| **Folder sync** | One file per Mac, record-level merge | See 6.2. |
| **Savelark bookmarks** in the search panel | Reads `library.json` by Savelark SPEC 7.3, never writes | Live bookmarks only (web pages, and Savelark 1.2’s local PDFs and books); nothing if Savelark isn't installed. |
| **Work mode** | Steps *Switch Profile* and *Open Savelark Collection* (`dogear://collection/<UUID>[/open]`), with a one-sheet builder | Needs Savelark 1.2 or later (test build `nightly-Savelark--features`). |
| **Describe it** | On-device model with a fixed answer format (`DescribeLogic.swift`, `DescribeSheet.swift`) | See 6.5. |
| **Around the notch** (display mode) | `safeAreaInsets` and the auxiliary top areas of `NSScreen`; own panel above the menu bar (`NotchLogic.swift`, `NotchBar.swift`) | At rest only a thin edge under the notch, so no menu or status item is covered. Pointing at it opens a tray: half the items left, half right, the rest in rows below. No notched display in use → floating bar, switching as displays change. |

### 6.1 Assistant server
- Speaks MCP 2026-07-28 (stateless) and the older handshake revisions; tools only, plain JSON. Requests with an `Origin` header (web pages) or a foreign `Host` are refused before anything else is read.
- Tools: `list_actions`, `get_action`, `run_action`, `create_action`, `update_action`, `delete_action`.
- Creating, changing and deleting always show a dialog with the complete content (built from the encoded data, so no field can be missing; invisible characters are made visible). Return and Esc decline. A change is applied only if the action is still the version that was shown.
- Running an action marked *Ask before running* uses its normal confirmation, naming the assistant. Unmarked actions run without a question.
- HTTP headers are never shown to the assistant, and a hidden header is dropped if the assistant points the step at another host.

### 6.2 Sync
- Folder: `iCloud Drive/LagoonBar` or any folder. Each Mac writes only `lagoonbar-<deviceID>.json`: `{ format, version: 1, deviceID, deviceName, writtenAt, records }`.
- Records: `bar:<id>`, `node:<id>`, `profile:<id>` and `order:<parent>`, each `{ payload (JSON text), parent?, bar?, deleted, modified, moved }`. The newer stamp wins, separately for content and position, so edits to different actions, or editing here and moving there, both survive. Tombstones last 180 days. Unknown keys from a newer version are kept.
- Joining combines both sides, merges identical starter menus and keeps `config-before-sync-<time>.json`. Later merges keep a daily `config-last-sync-backup.json`.
- **Automations from other Macs are held**: a live script, or an action with an automatic trigger, that is new or changed waits until allowed on this Mac, unless the user chose to trust their other Macs. The hold is saved before the content.
- Not synced: settings, clipboard history, layouts, images, the assistant key, the active profile.

### 6.3 Configuration
`Config.currentVersion = 3`; only new fields, all with v1.1-compatible defaults. A v2 file is kept once as `config-v2-backup.json`. A trigger kind this version doesn't know is switched off instead of turning into a schedule.

### 6.4 Signed builds
`Support/Switchboard.entitlements` holds the hardened-runtime entitlements: Apple events, calendars and location. The file also exists on `app/Switchboard--signed` with only the first; when that branch is merged, keep this fuller version.

### 6.5 Describe it
- The model may only pick from 17 step kinds or `not_possible`, and has to quote the words of the request each step covers.
- Everything it names is checked against this Mac: installed apps, Apple Shortcuts, layouts, profiles, settings, keys, link schemes. What doesn't match is listed under *Not included* instead of being guessed. Parts of the request that no step quotes are listed too, and a whole-Mac setting is refused for a wish about one app (“mute Slack”).
- The result opens in the step editor as a draft. Nothing is saved or run before *Add to Menu*. Scripts are shown in full, need a tick that they were read, and ask before every run.

## 7. v1.3 (version 1.3.0 build 4)

- **Name:** Switchboard is LagoonBar, because another Mac menu bar app is called Switchboard. Bundle ID `com.inertiaprojects.lagoonbar`; the first launch copies the old folder and leaves it in place. `switchboard://` links keep working. Sync files are named `lagoonbar-<deviceID>.json` in `iCloud Drive/LagoonBar`.
- **Look:** app icon (one button on a lagoon, a sibling of LagoonDock's) and a menu bar logo (a bar with a menu under it).
- **Licence:** one-time, no trial. `LicenseCenter.gate` hands every service an empty configuration while there is no licence, so nothing is shown, registered or watched and the saved setup stays as it is.
- **Savelark** is Dogear's new name. It kept Dogear's bundle ID, data folder and `dogear://` links, so both work.

## 8. Later

- Launcher themes, ⌘K item actions in the launcher, web search fallback.
- Triple-press / press-and-hold triggers; per-trigger "only while app X is frontmost".
- Streamable live scripts (`~~~`), webviews, the rest of SwiftBar `<swiftbar.*>` metadata (only the title is read), watching a plugin folder for new files.
- Sparkle auto-update; syncing custom images.
- A public action gallery.
- Multi-select in the editor, Sort A–Z, aliases (ExtraBar organizing extras).
- Export with placeholders instead of real values; conflict handling on import (keep both / replace / skip).
- Dimming an app item's icon when the app isn't running.
