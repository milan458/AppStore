# Switchboard — Product Spec (v1)

Switchboard is a menu-bar action launcher for macOS: you build your own menu bar items, fill them with precise actions (apps, deep links, scripts, Shortcuts, keystrokes, snippets, system toggles, multi-step chains) and trigger them from the bar, a global hotkey, a search panel or a URL.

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

| Feature in Switchboard | Taken from | Why |
|---|---|---|
| Live script items: header line(s) in the bar, `---` separates menu lines, `--` prefixes nest submenus, `| key=value` params (`href`, `bash`, `param0…N`, `terminal`, `refresh`, `color`, `sfimage`, `checked`, `tooltip`, `size`, `disabled`), multiple header lines cycle | **SwiftBar / xbar** plugin format (github.com/swiftbar/SwiftBar README) | The best-loved "status in the menu bar" model; users can paste existing plugin scripts. Interval is set in the UI instead of the filename. |
| `OS_APPEARANCE` env var for live scripts | SwiftBar | Lets scripts pick colors for light/dark. |
| Multi-step action chains with `{output}` passed to later steps | **BetterTouchTool** action sequences; Shortcuts | One menu item can do several things ("Focus mode" = hide others + keep awake + notify). |
| Prompted placeholders `{query}`, defaults `{name=default}`, built-ins `{clipboard}` `{date}` `{time}` `{datetime}` `{uuid}` `{app}` | **Raycast** Quicklinks / **Alfred** dynamic placeholders; ExtraBar deep-link parameters | One generic mechanism for deep links, quicklinks, snippets and HTTP calls. |
| "Ask before running" confirmation | Raycast script commands `needsConfirmation` | Guard destructive actions (Empty Trash, Quit). |
| Output modes: window / notification / copy to clipboard / silent | Raycast script command modes (`fullOutput`, `compact`, `silent`) + ExtraBar output window | Most scripts want a toast or the clipboard, not a window. |
| Global hotkey per action and per menu (Carbon `RegisterEventHotKey`) | BetterTouchTool / Hammerspoon `hs.hotkey` | Hotkeys need no Accessibility permission this way. |
| Search-all-actions panel (⌃⌥Space) | Raycast / Alfred; ExtraBar Launcher | Fast keyboard access to every action across every menu. |
| `switchboard://run/<id>` and `switchboard://run?name=Title` URLs, "Copy Link" | ExtraBar `extrabar://` links, Raycast deeplinks | Trigger from Raycast, Alfred, Shortcuts, Stream Deck, cron. |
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
- Accessory app (no Dock icon) except while a Switchboard window is open.
- A small **Switchboard control icon** (can be hidden) offers Search, Editor, hidden items, Refresh, Pause Hotkeys, Quit.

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
- URL scheme `switchboard://run/<uuid>`, `switchboard://run?name=…`, `switchboard://search`, `switchboard://refresh`, `switchboard://open`.
- Import (merge or replace) / export (all or one item) as JSON; configuration in `~/Library/Application Support/com.inertiaprojects.switchboard/config.json`; unreadable configs are backed up, never overwritten silently.
- 7 starter templates; first-run defaults (System toggles, Quick Links).
- Launch at login (SMAppService), onboarding, permissions page.

## 5. Later (not in v1)

- Presets/profiles with hotkeys and automatic switching per frontmost app (ExtraBar has manual presets; users asked for focus-based switching).
- Floating bar, notch mode, collapse-all mode; keyboard navigation of the bar with number badges.
- App-centric items (show an app's real icon, default app actions like New Window / Close All Windows via Accessibility).
- Built-in deep-link template library with "paste a link → fill parameters" for Zoom/Figma/Notion.
- Launcher extras: app search, System Settings panes, calculator, themes.
- Leader-key sequences and multi-press (double-tap ⌥) triggers; app-specific hotkeys; other triggers (schedule, on wake, on app launch).
- Streamable live scripts (`~~~`), webviews, SwiftBar `<swiftbar.*>` metadata, plugin folders.
- Import of SwiftBar plugin folders / xbar files as live items.
- Syntax highlighting in the script editor.
- Custom image icons (PNG upload, URL).
- iCloud sync, Sparkle auto-update, Developer ID signing + notarization.
- Local MCP server so an AI assistant can edit the configuration.
