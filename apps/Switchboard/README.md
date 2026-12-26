# LagoonBar

*Called Switchboard up to 1.2. The folder, branches and Swift module keep that name.*

A menu-bar action launcher for macOS 14+ by Inertia Projects (version 1.3.0). Build your own menu bar items, fill them with actions (apps, deep links, scripts, Shortcuts, keystrokes, text snippets, system toggles, multi-step chains), and trigger them from the bar, a global hotkey, the search panel or a `lagoonbar://` link. Live script items show command output right in the menu bar (SwiftBar-style).

See [SPEC.md](SPEC.md) for the research, the competitor features adopted, the UI decisions and the roadmap.

## Build

SwiftPM package, no dependencies. CI builds it on macOS and publishes `LagoonBar.zip` as the `nightly-Switchboard` prerelease.

```sh
cd apps/Switchboard && swift build -c release
../../scripts/bundle-app.sh Switchboard   # → dist/LagoonBar.app (ad-hoc signed)
```

The app is ad-hoc signed and not notarized: the first time, **right-click → Open** (or System Settings → Privacy & Security → Open Anyway). Move it to /Applications before turning on Launch at Login.

Tests: `swift test` runs the unit tests (Mac). CI also starts the bundled app and checks it from outside (`Tests/smoke.py`, CI only: it replaces the configuration).

Config file: `~/Library/Application Support/com.inertiaprojects.lagoonbar/config.json` (delete it to start fresh; an unreadable file is backed up next to it, never overwritten).

## Licences
Sold through Dodo Payments, one-time. No trial; 7-day refunds. Code: `Core/License.swift`, `UI/LicenseSettingsView.swift` (from LagoonDock).

| Macs | Launch offer | Regular |
|---|---|---|
| 2 | $9.99 | $14.99 |
| 4 | $19.99 | $24.99 |
| 6 | $24.99 | $29.99 |

- Without a licence no menus, shortcuts, live items or automations run. The editor opens, and the setup is never changed.
- A key is checked about every 30 days and keeps working offline for 30 more. Only keys for a product whose name starts with "LagoonBar" are accepted.
- **Ending the launch offer:** change the three prices in Dodo, then set `LicensePlan.launchOffer` to false.
- **Test builds** (`LicenseTesting` in Info.plist) run without a licence; Licence › *Ask for a licence* tries the locked state with Dodo's test mode. **A release must remove `LicenseTesting` and fill in the three `liveProduct` ids.**
- `lagoonbar://activate?key=…` fills the key in; the person still presses Activate.

## Morning test checklist

**First run**
1. Download `LagoonBar.zip` from the `nightly-Switchboard` release, unzip, move to /Applications, right-click → Open.
2. The welcome window appears (3 pages). Page 2: click *Grant Access…* for Accessibility, switch LagoonBar on; the row turns ✓ within ~2 s. Page 3: tick a couple of templates (e.g. Live: World Clock, Text Snippets) → *Start Using LagoonBar*. The editor opens.
3. Menu bar now shows: the LagoonBar control icon (two switches), **System**, **Quick Links**, plus anything you ticked.

**Menus & actions**
4. System menu → *Dark Mode* toggles appearance (first time macOS asks to let LagoonBar control System Events → OK). Reopen the menu: the ✓ matches the current state.
5. System → *Show Hidden Files in Finder* → Finder relaunches showing dotfiles; run again to revert.
6. System → *Keep Mac Awake* → ✓ appears; again → off.
7. System → *Empty Trash* → asks for confirmation first (Cancel is fine).
8. Quick Links → *Search Google* → a dialog asks for “Query” → Safari/Chrome opens the search.
9. Quick Links → *Translate Clipboard* with text on the clipboard → opens Google Translate with it.

**Editor**
10. Editor: sidebar *+* → *New Menu*. Rename it in the header, pick an icon in *Menu Bar Item* tab, set an icon color → the bar icon updates within a second.
11. In *Menu* tab: *Add* → *Action*. In the inspector, *Add First Step* → *Run Shell Script*; leave `echo "Hello from LagoonBar"`; Output = Output window. Click *Run* → floating output panel shows the text, exit 0, closes after 10 s (tick *Keep Open* to keep it).
12. Add a second step → *Show Notification* with `Got: {output}` → Run → notification says “Got: Hello from LagoonBar” (allow notifications if asked).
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
23. Settings: toggle *Launch at login* (app must be in /Applications); hide the LagoonBar icon (each menu keeps an *Edit…* entry).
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
32. LagoonBar icon → *Profile* section → *All Items* brings everything back.
33. Add a second profile, add *Safari* under “Switch automatically…”, turn on automatic switching. Click into Safari → its items appear; click into Finder → back to the active profile.
34. An action hotkey of an item that is not in the active profile does nothing; switching to a profile containing it makes it work.

**Display modes & keyboard navigation**
35. LagoonBar icon → *Display → Floating bar*: items move into a floating bar near the top. Drag it by the ⋮⋮ handle; quit and relaunch → it returns to the same place. On a second display, its own position is remembered. Settings → Display → Large/Small resizes it.
36. Click a floating item → its menu drops down; run an action → the app you were in stays focused.
37. *Display → Collapsed*: only the LagoonBar icon remains; its menu lists each item as a submenu (live items show their current text).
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
52. *Pause Hotkeys* in the LagoonBar menu also pauses leader keys and double-taps (schedules keep running).

**Search panel**
53. ⌃⌥Space → type `safa` → Safari (with its real icon) appears below your matching actions → Return opens it.
54. Type `displays` → *Displays* (System Settings). Type `12*(3+4)` → “= 84” on top; Return copies 84 (HUD confirms).
55. Settings → Search Actions: turning off apps/settings/calculator removes them.

**Editor polish**
56. Item → *Menu Bar Item* tab → Custom image → *Choose Image File…* (a PNG) → the menu bar shows it; tick *Monochrome* for template rendering. *From a Link…* with an https PNG works too. Same for actions/submenus.
57. Shell/Python/AppleScript editors color keywords, strings (orange), comments (grey) and `$vars` (teal).
58. Sidebar ⇪ → *Import SwiftBar/xbar Plugin Folder…* → choose a folder with e.g. `cpu.10s.sh` → a live item per file, refreshing every 10 s, named from `<xbar.title>` or the file name; editing the file changes the item.

## v1.2 test checklist

Everything new is off until you turn it on. After the first launch of 1.2, `config-v2-backup.json` sits next to `config.json` and your menus look as before. Steps marked **(CI)** are also checked automatically on a CI Mac.

**Packs**
59. *Packs & Templates* → *Add Pack* on Developer, Designer and Meetings → their menus appear in the bar; the card says “Added”. In onboarding (Settings → *Show Welcome Guide Again*), page 3 offers the same packs.
60. Design → *Pick a Color, Copy as Hex* → choose a color → paste: `#RRGGBB`. *Capture Area to Clipboard* asks for Screen Recording once.
61. Dev Servers → *What Is Listening on My Ports* lists servers. Start `python3 -m http.server 3000`, then *Stop the Server on Port 3000* asks first and stops it.

**Next meeting**
62. *Next Meeting* → turn on → allow calendar access. Create an event 12 minutes from now with a `https://zoom.us/j/123456789` link in the notes → “Name · in 12 min” appears in the bar.
63. Click → the menu opens. At under 10 minutes, click → the call opens (the Zoom app if installed). Right-click always opens the menu.
64. Untick the event's calendar on the page → the item goes away. A declined or all-day event never shows.

**Clipboard history**
65. *Clipboard History* → turn on. Copy a few texts, press ⌃⌥Space and type part of one → it's listed; Return copies it. **(CI: recording)**
66. Search panel → *Clipboard History* → only copies; ⌘⌫ with an empty search field forgets the selected one.
67. Copy a password from your password manager → it isn't listed. **(CI: concealed marker)** Add TextEdit to the excluded apps → copies from it aren't listed.
68. *Clear All…* empties it. Turning the feature off asks whether to erase.

**Window layouts**
69. *Window Layouts* → *Save Current Windows…* “Work”. Move windows around → *Restore* → they go back, sizes included.
70. With a second display: save, unplug it, restore → its windows land on the main display in the same proportions, and a note names the missing display. Plug it in again, restore → back where they were.
71. *Add as Action to…* → run it from the menu.

**New triggers**
72. Action → *When a file or folder changes* → a folder → put a file in it → runs once, about a second later. **(CI)**
73. *When joining a Wi-Fi network*, network empty → turn Wi-Fi off and on → runs within about 20 s. With a name: allow Location, *Use Current*, repeat; another network doesn't run it.
74. *When a display is connected / disconnected* → plug and unplug one → runs about 2 s later. Closing the lid counts as disconnecting the built-in display.

**AI text** (macOS 26 with Apple Intelligence on; otherwise nothing of it is shown)
75. Add the *Writing Help* pack. Select a sentence with typos in Notes → *Fix Spelling and Grammar* → replaced. ⌘Z undoes it.
76. Select text in Safari → *Translate to English* → shown in a window. Start one and click elsewhere before it finishes → the result is copied, not pasted.

**AI assistants**
77. *AI Assistants* → turn on → copy the Claude Code command into Terminal → ask Claude to list your LagoonBar actions and run a harmless one. **(CI: list and run)**
78. Ask it to add an action → a dialog shows the full content; Return declines; *Allow* adds it. Same for changing and deleting.
79. Turn on *Ask before running* for an action and ask Claude to run it → your confirmation appears and names the assistant.

**Sync** (two Macs, or two user accounts with a shared folder)
80. Turn it on on both → menus are combined; System and Quick Links aren't doubled. Edit different actions of one menu on each Mac → both edits arrive. **(CI: receiving a menu)**
81. Add a live script or schedule on Mac A → on Mac B it appears under *Automations from Other Macs* and doesn't run until allowed. **(CI)**
82. Delete an action on A → gone on B.

**Savelark**
83. With Savelark installed, type part of a bookmark title in the search panel → listed; Return opens it. Trashed bookmarks don't appear. *Savelark Bookmarks* lists only bookmarks.
84. Menu → *Add → Work Mode…* → a collection and a profile → running it switches the profile and opens the bookmarks. **Needs Savelark 1.2 or later (test build `nightly-Savelark--features`).**

**Describe it** (macOS 26 with Apple Intelligence on; otherwise not shown)
85. Menu → *Add → Describe It…* → “open Zoom, mute Slack and start a timer for 5 minutes” → steps appear for review; muting Slack is listed under *Not included* (LagoonBar can only mute the whole Mac). *Cancel* leaves the menu unchanged; *Add to Menu* adds it and selects it.
86. Ask for something that needs a script → the complete script is shown, and *Add to Menu* stays off until you tick that you read it.

**Around the notch** (MacBook with a notch)
87. LagoonBar icon → *Display → Around the notch* → items leave the menu bar. Point at the notch → they open left, right and below it; click one → its menu. Move away → it closes. ⌃⌥K opens it with number badges.
88. Close the lid with an external display connected → the floating bar takes over; open it → back around the notch. On a Mac without a notch the floating bar is used from the start.

**Name, licence (1.3)**
89. With Switchboard 1.2 used before: open LagoonBar → the same menus are there. Quit and delete the old Switchboard app, or both run side by side. Grant Accessibility and the other permissions again: macOS sees a new app.
90. Licence page → *Ask for a licence* → the menus go away and the icon's menu offers *Enter or Buy a Licence…*. *Buy* opens Dodo's test checkout ($9.99); pay with a test card, paste the emailed key → *Activate* → everything is back. *Deactivate This Mac…* locks it again.

## Known gaps / risks

- **Not notarized** (ad-hoc signature). Gatekeeper needs right-click → Open. Each new build has a new signature, so macOS may ask again for Accessibility: remove the old LagoonBar entry in Privacy & Security → Accessibility and add the new one if keystrokes stop working.
- **Launch at login** uses `SMAppService.mainApp`; with ad-hoc signing it may show “requires approval” in System Settings → Login Items, or fail if run from outside /Applications.
- **Keystroke / Type Text / Lock Screen** need Accessibility. Type Text pastes via ⌘V (apps that block paste, e.g. some password fields, won't accept it).
- **Dark Mode & Dock toggles** use System Events (Automation prompt on first use). Hidden files / desktop icons relaunch Finder. Wi-Fi uses `networksetup` and may need an admin user.
- **New menu bar items appear to the left** of existing ones (macOS behavior); ⌘-drag to arrange. On notched MacBooks items can be hidden behind the notch if the bar is crowded.
- The default search hotkey is ⌃⌥Space; if another app already owns it, it is listed under *Permissions → Shortcuts that couldn't be registered*. Change it in Settings.
- Live scripts are run with a 30 s timeout and the user's login shell profile by default; streamable SwiftBar plugins (`~~~`) and `<swiftbar.*>` metadata are not supported.
- Notifications use UserNotifications; the very first notification may be dropped while macOS asks for permission.
- The app icon is a first draft generated for this build.
- v1.1 adds a default ⌃⌥K hotkey (keyboard navigation; ⌃⌥B is Savelark's, and a config from an early 1.1 nightly that stored ⌃⌥B as the default is moved to ⌃⌥K on launch). If another app owns it, it's listed under *Permissions → Shortcuts that couldn't be registered*; change it in Settings → Display.
- Double-tap triggers use a listen-only keyboard monitor; some macOS versions also ask for **Input Monitoring** (Permissions page has a row for it). It turns itself off for the session if macOS keeps pausing it.
- New Window / Close All Windows depend on the app's menus and window buttons being accessible; apps with custom UI (some Electron apps) fall back to ⌘N / ⌥⌘W.
- Some System Settings pane links differ between macOS versions; a wrong one just opens System Settings.
- Scheduled/wake/app triggers run actions unattended: an action that asks for placeholders or confirmation will pop its dialog when the trigger fires.
- v1.2: **Wi-Fi names** need Location permission (a macOS rule); “any network” works without it. Location, calendar and Accessibility grants may be asked again after each new nightly.
- v1.2: **Window layouts** cover the current Space only. Some apps refuse to be resized, or snap to their own sizes.
- v1.2: macOS may one day ask before apps read the clipboard in the background; the Clipboard History page says so if it is blocked. The history file is readable only by your account but not encrypted.
- v1.2: **Sync** doesn't carry custom image icons: an item with one shows its symbol on the other Mac. A Mac that hasn't synced for more than 180 days can bring deleted items back. API keys written in actions are part of the synced file.
- v1.2: assistants can run any action not marked “Ask before running”, without asking.
- Checked on a CI Mac: start-up, migration, the assistant server, file triggers, clipboard rules, receiving a sync, and (with TextEdit) moving a window back and replacing selected text. The calendar, Wi-Fi and display triggers, the AI model’s answers, the notch, and clicking through the windows have not been tried on a real Mac.
