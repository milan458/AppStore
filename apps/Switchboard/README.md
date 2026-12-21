# Switchboard

A menu-bar action launcher for macOS 14+ by Inertia Projects. Build your own menu bar items, fill them with actions (apps, deep links, scripts, Shortcuts, keystrokes, text snippets, system toggles, multi-step chains), and trigger them from the bar, a global hotkey, the search panel or a `switchboard://` link. Live script items show command output right in the menu bar (SwiftBar-style).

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

## Known gaps / risks

- **Not notarized** (ad-hoc signature). Gatekeeper needs right-click → Open. Each new build has a new signature, so macOS may ask again for Accessibility: remove the old Switchboard entry in Privacy & Security → Accessibility and add the new one if keystrokes stop working.
- **Launch at login** uses `SMAppService.mainApp`; with ad-hoc signing it may show “requires approval” in System Settings → Login Items, or fail if run from outside /Applications.
- **Keystroke / Type Text / Lock Screen** need Accessibility. Type Text pastes via ⌘V (apps that block paste, e.g. some password fields, won't accept it).
- **Dark Mode & Dock toggles** use System Events (Automation prompt on first use). Hidden files / desktop icons relaunch Finder. Wi-Fi uses `networksetup` and may need an admin user.
- **New menu bar items appear to the left** of existing ones (macOS behavior); ⌘-drag to arrange. On notched MacBooks items can be hidden behind the notch if the bar is crowded.
- The default search hotkey is ⌃⌥Space; if another app already owns it, it is listed under *Permissions → Shortcuts that couldn't be registered*. Change it in Settings.
- Live scripts are run with a 30 s timeout and the user's login shell profile by default; streamable SwiftBar plugins (`~~~`) and `<swiftbar.*>` metadata are not supported.
- Notifications use UserNotifications; the very first notification may be dropped while macOS asks for permission.
- The app icon is a first draft generated for this build. No presets/profiles, floating bar, notch mode or keyboard navigation of the bar (see SPEC “Later”).
- Untested on real hardware: everything compiles in CI, but behavior has only been reasoned about, not clicked through.
