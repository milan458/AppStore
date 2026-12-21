# Switchboard

A menu-bar action launcher for macOS 14+ by Inertia Projects (version 1.1.0). Build your own menu bar items, fill them with actions (apps, deep links, scripts, Shortcuts, keystrokes, text snippets, system toggles, multi-step chains), and trigger them from the bar, a global hotkey, the search panel or a `switchboard://` link. Live script items show command output right in the menu bar (SwiftBar-style).

See [SPEC.md](SPEC.md) for the research, the competitor features adopted, the UI decisions and the roadmap.

## Build

SwiftPM package, no dependencies. CI builds it on macOS and publishes `Switchboard.zip` as the `nightly-Switchboard` prerelease.

```sh
cd apps/Switchboard && swift build -c release
../../scripts/bundle-app.sh Switchboard   # → dist/Switchboard.app (ad-hoc signed)
```

The app is ad-hoc signed and not notarized: the first time, **right-click → Open** (or System Settings → Privacy & Security → Open Anyway). Move it to /Applications before turning on Launch at Login.

Config file: `~/Library/Application Support/com.inertiaprojects.switchboard/config.json` (delete it to start fresh; an unreadable file is backed up next to it, never overwritten).

## Morning test checklist

**First run**
1. Download `Switchboard.zip` from the `nightly-Switchboard` release, unzip, move to /Applications, right-click → Open.
2. The welcome window appears (3 pages). Page 2: click *Grant Access…* for Accessibility, switch Switchboard on; the row turns ✓ within ~2 s. Page 3: tick a couple of templates (e.g. Live: World Clock, Text Snippets) → *Start Using Switchboard*. The editor opens.
3. Menu bar now shows: the Switchboard control icon (two switches), **System**, **Quick Links**, plus anything you ticked.

**Menus & actions**
4. System menu → *Dark Mode* toggles appearance (first time macOS asks to let Switchboard control System Events → OK). Reopen the menu: the ✓ matches the current state.
5. System → *Show Hidden Files in Finder* → Finder relaunches showing dotfiles; run again to revert.
6. System → *Keep Mac Awake* → ✓ appears; again → off.
7. System → *Empty Trash* → asks for confirmation first (Cancel is fine).
8. Quick Links → *Search Google* → a dialog asks for “Query” → Safari/Chrome opens the search.
9. Quick Links → *Translate Clipboard* with text on the clipboard → opens Google Translate with it.

**Editor**
10. Editor: sidebar *+* → *New Menu*. Rename it in the header, pick an icon in *Menu Bar Item* tab, set an icon color → the bar icon updates within a second.
11. In *Menu* tab: *Add* → *Action*. In the inspector, *Add First Step* → *Run Shell Script*; leave `echo "Hello from Switchboard"`; Output = Output window. Click *Run* → floating output panel shows the text, exit 0, closes after 10 s (tick *Keep Open* to keep it).
12. Add a second step → *Show Notification* with `Got: {output}` → Run → notification says “Got: Hello from Switchboard” (allow notifications if asked).
13. Add a *Submenu*, click its ➜ chevron to drill in, add an action inside, use the breadcrumb to go back. Drag rows to reorder; right-click → *Move To* another submenu or another menu bar item.
14. Record a global shortcut for an action (click the recorder, press e.g. ⌃⌥⌘H). Switch to another app and press it → the action runs.
15. Add a *Send Keyboard Shortcut* step (record ⌘T, Send to = Safari) → running it opens a new Safari tab.
16. Snippets template → *Type Today's Date* while the cursor is in TextEdit → today's date is typed; your clipboard is restored afterwards.
17. Add *Run Shortcut* → *Choose* lists your Shortcuts → pick one → Run.
18. Right-click an action → *Copy Link*; in Terminal run `open "<link>"` → it runs.

**Live items**
19. Templates → *Live: System Stats* → battery and load appear in the bar; the menu shows details and a *Top CPU processes* submenu; *Refresh* re-runs it. *Live: World Clock* cycles NYC/LDN every 5 s.
20. Paste an existing SwiftBar/xbar plugin script into *Live Output* → *Run Script Now* shows the raw output.

**Search, import/export, settings**
21. Press **⌃⌥Space** → search panel appears over the current app; type part of an action name, ↑↓, ↩ runs it, ⎋ closes.
22. Sidebar ⇪ button → *Export All…*, then *Import (Add to Current)…* the same file → items are duplicated with new IDs.
23. Settings: toggle *Launch at login* (app must be in /Applications); hide the Switchboard icon (each menu keeps an *Edit…* entry).
24. Quit and relaunch → everything is restored; ⌘-dragged positions are kept.

## v1.1 test checklist

Start from a v1 config if you have one (to check migration): after the first launch of 1.1, `config-v1-backup.json` sits next to `config.json` and everything looks as before.

**Robustness (regressions to watch for)**
25. New action → shell step `sleep 100 & echo started` → Run. The output window shows “started” and finishes within ~2 s (v1 hung here).
26. Shell step `sleep 300` → Run → **Stop** in the output window → finishes at once; `pgrep sleep` in Terminal shows no leftover `sleep 300`.
27. Live item with script `sleep 40; echo hi` → after ~30 s the item shows a timeout warning in its menu and keeps refreshing afterwards (not frozen).
28. Record ⌃⌥⌘T on a *Send Keyboard Shortcut* step (keys ⌘T, Send to = Safari). Press the hotkey while in Notes → Safari comes forward and opens a tab (no stray ⌃⌥ characters).
29. *Type Text* step triggered by a hotkey while in TextEdit → text lands in TextEdit; clipboard restored.
30. Live item → *Live Output* tab: typing in the script does **not** run it; the orange “not applied” label shows; **Apply & Run** (⌘S) runs it.

**Profiles**
31. Editor → *Profiles* → *New Profile* (“Work”, all visible items ticked). Untick *System* → it disappears from the menu bar. Set a switch shortcut; pressing it shows a HUD.
32. Switchboard icon → *Profile* section → *All Items* brings everything back.
33. Add a second profile, add *Safari* under “Switch automatically…”, turn on automatic switching. Click into Safari → its items appear; click into Finder → back to the active profile.
34. An action hotkey of an item that is not in the active profile does nothing; switching to a profile containing it makes it work.

**Display modes & keyboard navigation**
35. Switchboard icon → *Display → Floating bar*: items move into a floating bar near the top. Drag it by the ⋮⋮ handle; quit and relaunch → it returns to the same place. On a second display, its own position is remembered. Settings → Display → Large/Small resizes it.
36. Click a floating item → its menu drops down; run an action → the app you were in stays focused.
37. *Display → Collapsed*: only the Switchboard icon remains; its menu lists each item as a submenu (live items show their current text).
38. Back to *Menu bar*. Press **⌃⌥K** → numbers appear under each item; press 2 → the second item's menu opens. Again ⌃⌥K → ← → moves the highlight, Return opens, Esc cancels.

**Deep links**
39. Add → *Deep Link → Zoom → Join Meeting* → Run → dialog asks for Meeting Id and Passcode → Zoom opens (if installed).
40. Copy a `https://…zoom.us/j/123456789?pwd=abc` link → Add → *Deep Link → From a … Link…* → action “Join Zoom 123456789” with `zoommtg://zoom.us/join?confno=123456789&pwd=abc`.
41. Same with a Figma file link (opens in the Figma app) and a Notion page link (`notion://www.notion.so/<id>`).
42. In an *Open URL* step paste `https://www.google.com/search?q=cats` → *Make Parameters* → becomes `…?q={q=cats}`; running asks “Q” pre-filled with “cats”.
43. *Library → System Settings → Displays* opens that pane.

**App items**
44. Sidebar + → *New App Item…* → choose Safari. The menu bar shows Safari's icon; its menu starts with “Show Safari / New Window / Close All Windows / Hide / Quit”.
45. *New Window* (Accessibility granted) opens a new Safari window; *Close All Windows* closes them; with Safari quit, the header says “not running” and Hide/Quit are greyed.
46. *Menu Bar Item* tab → When clicked → *Open the app*: left-click opens Safari, right-click shows the menu.

**Triggers**
47. Settings → Keyboard Triggers → set Leader key ⌃⌥Space. On an action add trigger *Leader key sequence*, record **T**. Press ⌃⌥Space → HUD lists “T  <action>”; press T → it runs and the T doesn't reach the frontmost app.
48. Add trigger *Double-tap ⌥* (Accessibility on). Settings shows “Double-tap monitor: Running (listen-only)”. Double-tap ⌥ → runs; typing normally never triggers it.
49. *At a time of day*: set it two minutes ahead, today's weekday on → runs within ~10 s of that minute.
50. *Every N minutes* = 1 → runs about every minute. *When the Mac wakes* → sleep/wake → runs ~3 s after wake.
51. *When an app launches* = Calculator → open Calculator → runs. *When an app quits* similarly.
52. *Pause Hotkeys* in the Switchboard menu also pauses leader keys and double-taps (schedules keep running).

**Search panel**
53. ⌃⌥Space → type `safa` → Safari (with its real icon) appears below your matching actions → Return opens it.
54. Type `displays` → *Displays* (System Settings). Type `12*(3+4)` → “= 84” on top; Return copies 84 (HUD confirms).
55. Settings → Search Actions: turning off apps/settings/calculator removes them.

**Editor polish**
56. Item → *Menu Bar Item* tab → Custom image → *Choose Image File…* (a PNG) → the menu bar shows it; tick *Monochrome* for template rendering. *From a Link…* with an https PNG works too. Same for actions/submenus.
57. Shell/Python/AppleScript editors color keywords, strings (orange), comments (grey) and `$vars` (teal).
58. Sidebar ⇪ → *Import SwiftBar/xbar Plugin Folder…* → choose a folder with e.g. `cpu.10s.sh` → a live item per file, refreshing every 10 s, named from `<xbar.title>` or the file name; editing the file changes the item.

## Known gaps / risks

- **Not notarized** (ad-hoc signature). Gatekeeper needs right-click → Open. Each new build has a new signature, so macOS may ask again for Accessibility: remove the old Switchboard entry in Privacy & Security → Accessibility and add the new one if keystrokes stop working.
- **Launch at login** uses `SMAppService.mainApp`; with ad-hoc signing it may show “requires approval” in System Settings → Login Items, or fail if run from outside /Applications.
- **Keystroke / Type Text / Lock Screen** need Accessibility. Type Text pastes via ⌘V (apps that block paste, e.g. some password fields, won't accept it).
- **Dark Mode & Dock toggles** use System Events (Automation prompt on first use). Hidden files / desktop icons relaunch Finder. Wi-Fi uses `networksetup` and may need an admin user.
- **New menu bar items appear to the left** of existing ones (macOS behavior); ⌘-drag to arrange. On notched MacBooks items can be hidden behind the notch if the bar is crowded.
- The default search hotkey is ⌃⌥Space; if another app already owns it, it is listed under *Permissions → Shortcuts that couldn't be registered*. Change it in Settings.
- Live scripts are run with a 30 s timeout and the user's login shell profile by default; streamable SwiftBar plugins (`~~~`) and `<swiftbar.*>` metadata are not supported.
- Notifications use UserNotifications; the very first notification may be dropped while macOS asks for permission.
- The app icon is a first draft generated for this build. No notch mode yet (see SPEC “Later”).
- v1.1 adds a default ⌃⌥K hotkey (keyboard navigation; ⌃⌥B is Dogear's, and a config from an early 1.1 nightly that stored ⌃⌥B as the default is moved to ⌃⌥K on launch). If another app owns it, it's listed under *Permissions → Shortcuts that couldn't be registered*; change it in Settings → Display.
- Double-tap triggers use a listen-only keyboard monitor; some macOS versions also ask for **Input Monitoring** (Permissions page has a row for it). It turns itself off for the session if macOS keeps pausing it.
- New Window / Close All Windows depend on the app's menus and window buttons being accessible; apps with custom UI (some Electron apps) fall back to ⌘N / ⌥⌘W.
- Some System Settings pane links differ between macOS versions; a wrong one just opens System Settings.
- Scheduled/wake/app triggers run actions unattended: an action that asks for placeholders or confirmation will pop its dialog when the trigger fires.
- Untested on real hardware: everything compiles in CI, but behavior has only been reasoned about, not clicked through.
