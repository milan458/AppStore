# Testing the four apps

All four are at **v1.1.0** and compile and bundle on CI (Xcode 26.6, universal arm64 + x86_64). **None has been run on a real Mac yet**, so this is the first real run.

## Install (each app)
1. Download from [Releases](https://github.com/milan458/AppStore/releases): `nightly-Harbor`, `nightly-Switchboard`, `nightly-Dogear`, `nightly-Vanish` (ignore `nightly-Smoke`, a CI test).
2. Unzip, move the `.app` to **/Applications** (launch at login misbehaves elsewhere).
3. First launch: **right-click → Open** (builds are ad-hoc signed, not notarised). Or run `xattr -dr com.apple.quarantine /Applications/<App>.app`.
4. Grant permissions from each app's welcome window.

**Permissions reset with every new build.** Each nightly has a new ad-hoc signature, so macOS may ignore an earlier grant. If an app says a permission is missing while System Settings shows it on: select the app in that list, remove it with −, then add it again.

## What each app needs
| App | Accessibility | Screen Recording | Automation | Other |
|---|---|---|---|---|
| LagoonDock | To sit beside the macOS Dock; focusing windows from previews | Window previews | Music / Spotify (Now Playing), System Events | Calendar & Reminders, Microphone (Voice Memo), Desktop folder (Screenshots) |
| Switchboard | Keystrokes, Type Text, Lock, New Window / Close All, double-tap triggers | — | System Events (dark mode, Dock) | Notifications; Input Monitoring may be needed for double-tap triggers |
| Dogear | — | — | Each browser, once | Full Disk Access (Safari import only) |
| Vanish | Detecting closes | Window snapshots | — | — |

## Default shortcuts
- LagoonDock: ⌃⌥⌘D show/hide docks · ⌃⌥⌘P cycle profiles · ⌃⌥⌘1–9 apply Dock preset · ⌃⌥⌘0 restore original Dock
- Switchboard: ⌃⌥Space search all actions · ⌃⌥K keyboard navigation of the bar
- Dogear: ⌃⌥D save current tab · ⌃⌥B launcher
- Vanish: none (menu-bar item)

## Watch out for
- **LagoonDock:** applying a Dock preset restarts the macOS Dock (`killall Dock`). An "Original Dock (backup)" preset is saved on first launch; ⌃⌥⌘0 restores it, and the menu bar has "Undo Last Dock Switch" (last 10 Docks are kept).
- **Vanish:** the effect starts a frame or two after the window disappears. If the GPU Disintegrate looks wrong, turn off Settings › General › "Use the GPU". "Precise ⌘W snapshots" is experimental and off by default.
- **Dogear:** clicking "Don't Allow" on a browser prompt has to be undone in System Settings › Privacy & Security › Automation. The first v1.1 launch keeps `library-v1-backup.json`; v1 and v1.1 Macs can share a sync folder.
- **Switchboard:** the first v1.1 launch keeps `config-v1-backup.json`.

## LagoonDock looks (1.10)
1. Settings › Docks › Looks: rest the pointer on a look. The real dock wears it, and takes it off when the pointer leaves. Nothing is saved until you click.
2. Click a look, then Undo. Try Matched, Vivid and One Colour, and Bar, Islands and No Bar.
3. On Islands, add separators to the dock: each group gets its own surface. Point at a widget: its panel still grows out of the dock.
4. Settings › Docks › Appearance: change the tile colour. Text and accent change with it and stay readable.

## LagoonDock 1.24
Your cloud chats in the Agents panel. The hidden session's connection can only be tried on a real Mac.
1. Agents panel › "See your cloud chats here" › **Turn On**. Within about 20 seconds it says "In Claude's cloud", with the running ones by name and how many are idle.
2. Start a cloud chat: it shows up within about 25 seconds. When it finishes, the spider comes out with a tick and the panel lists it under "From your chats", without any notification from the Claude app.
3. Let a cloud chat ask you something: note whether the panel says "needs you".
4. Your chats at claude.ai/code have one called "LagoonDock". Note whether more of them pile up over a day.
5. Turn it off in Settings › Widgets › Agents, or quit LagoonDock: `ps ax | grep session-id` shows no session left.

## LagoonDock 1.23
Claude chats LagoonDock did not start.
1. Open the Agents panel and choose Settings › Widgets › Agents › **Also notice the Claude app's notifications**. Allow Accessibility if macOS asks.
2. Keep the Claude app open, with its notifications on in System Settings › Notifications (Banners or Alerts) and no Focus on.
3. Start a cloud chat in the Claude app, look at something else and wait for it to finish. When the Claude app's notification shows, the spider should come out with a tick and go home. The Agents tile says what it was, and the panel lists it under "From your chats".
4. Press **Open** while the notification is still on screen: it should open that chat. Later, it opens the Claude app.
5. Start Claude Code in Terminal and give it something that needs permission: within about 10 seconds the spider stops with a "!". Click the spider: it brings Terminal to the front.
6. Agents panel › ••• › **Open Claude App** opens the Claude app, not the website.
7. Settings › Widgets › Agents has a switch for each: the spider's news, and cloud chats.
8. Click LagoonDock's own "Claude finished" notification: the Agents panel opens at that task, and the Settings window stays shut.

Not known until tried on a real Mac: the exact words the Claude app uses (they decide between "!" and a tick), and whether claude.ai in a browser shows notifications at all.

## LagoonDock 1.22
1. The Agents panel is only as tall as its content. Open and close a task, or start one: the panel grows and shrinks with it, up to its old full height, and then the list scrolls.
2. Pulled out onto the desktop, its top edge stays where it is while it changes.

## LagoonDock 1.21
1. If Claude Code's sign-in has run out, a task in Agents says so: **Sign In…** opens Terminal and your browser, **Try Again** asks the same thing again. This sign-in is separate from the Claude app's.
2. In the Agents panel, click the folder: under **In Claude's Cloud** choose a GitHub repository (your own are listed when the GitHub widget is connected; **Other Repository…** takes any). Type a task and press **Open in Claude**. claude.ai/code opens with both filled in: choose the environment and send it.
3. Choosing a folder again runs tasks on this Mac.
4. On a glass dock, open a panel over desktop icons: their names no longer show through.

## LagoonDock 1.20
1. Settings › Style Maker. Pick a widget, describe a style ("A candle that burns down while I work") and press **Make It**. It takes a minute or two with your own Claude Code.
2. The three sizes show at the top. **Use It** puts it on every widget of that kind. It is also in the widget's right-click menu under Style, and in Settings › Widgets.
3. Type a change ("Make the numbers bigger, and use my dock's colours") and press **Change It**. **Undo Change** brings the last one back.
4. Change the dock's look: styles that use the dock's colours change with it, and words stay readable on all of them.
5. **Copy, to Share** in a style's ••• menu, then **Paste a Style**, makes a second copy. **Copy the Question** works in any Claude chat, without Claude Code.
6. Made styles only show: buttons that some widgets have on the tile (play, pause) are in the panel you get by clicking it.

## LagoonDock 1.19
1. The Agents widget is now a spider asleep in an air bubble. Give it a task and press Run: the panel closes, the spider wakes, pops out with a splash and walks along the dock while the agent works.
2. Click icons under and beside it: every click reaches the icon, and the spider makes way for the pointer.
3. When the agent asks something the spider stops, raises its front legs and shows "!". Click it or the widget to answer.
4. When the task is done it hops, shows a tick, walks home and dives in. The widget says Done until you open the result.
5. Start two tasks: one spider, with a small 2. It goes home after the last one.
6. Settings › Widgets › Agents › The Spider: keep it in its bubble, or change its colour. With Reduce Motion it stays in its bubble.
7. The menu bar shows the plain dock symbol again. The 1.18 spider is still there under Settings › General › Menu bar.
8. Try docks on the left, right and top, one that hides itself, and two displays.

## LagoonDock 1.18
1. A small pixel spider sleeps in its air bubble in the menu bar and breathes. Check it on a light and a dark wallpaper.
2. Run a task in Agents: it walks. When the agent asks something it jumps beside a "!" (and a number when there is more than one question). When the task is done it shows a tick for a few seconds.
3. Click it while it jumps: the question is at the top of the menu and opens the Agents panel. **Give an Agent a Task…** opens the panel too.
4. Settings › General › Menu bar: choose Spider, Spider, Holding Still or Dock Symbol.
5. In the same place, choose a **Colour**: black or white, changes with its mood, a ready-made colour or your own. Switch between a light and a dark wallpaper: it stays easy to see.

## LagoonDock 1.17
Agents runs tasks with the Claude Code or Codex already on your Mac. Try it in a folder you can afford to change.
1. Add the Agents widget (Developer), then click it or press ⌃⌥⌘T. Settings › Widgets › Agents shows what it found.
2. Choose a folder, type a small task ("Make hello.txt with a poem in it") and press Return.
3. It asks before it writes the file. Try Don't Allow once, then again with Allow.
4. Reply to a finished task, stop one half way, and use Open in Terminal: the conversation carries on there.
5. Start `claude` in Terminal yourself: it shows under "Also open on this Mac", and says when it needs you.
6. Quit LagoonDock during a task: it warns you first.

## LagoonDock 1.16

1. Settings › **Looks**: the six new ones are Sea Chart, Boat Deck, Record Sleeve, Reef, Weatherglass and Pixel Pier.
2. **Weatherglass** needs a city (Settings › Widgets › Weather). Without one it only knows day from night by the clock.
3. **Record Sleeve**: play something in Music or Spotify. The colours change within a few seconds of the album.
4. Widgets whose style you never picked now follow the look. Pick a style and it stays, whatever the look. **Follow the Look** undoes that.
5. Settings › **Widgets**: CPU, Memory, Disk, Battery, Timer, Water, Moon, Quote and others now have more than one style.

## LagoonDock 1.15

1. Open Settings. The menu on the left has three groups; type in **Search settings** (try "goal", "corner" or "GitHub") and click a result.
2. **Looks**: pick **All docks** or one dock at the top right. Point at a look: the dock at the top and your real dock both try it on. **Undo** is at the bottom.
3. **Widgets**: choose a widget, then a style. It changes in every dock. Each place it is used has its own size and style further down.
4. Everything from the old pages is still there: size and behaviour are under **Docks**, background and colours under **Material**, position under **Position and Displays**, window previews under **Panels and Previews**, profiles under **Automation**.

## LagoonDock 1.14

1. Drag a widget straight away from the dock. The water stretches, breaks into drops, and each drop ripples the dock. The widget stays on the desktop; the dock keeps its own.
2. Let go early: it goes back. Drag a widget **along** the dock: it still changes the order.
3. Drag the one on the desktop back to the dock: it sinks in. Click it for its whole panel; drag the panel by its top. Right-click for size, style and **Keep in Front of Windows**.
4. Open a widget's panel and drag its top: the whole panel comes out.
5. Quit and open LagoonDock: the widgets are where you left them.
6. Settings › General › **Water effect** off: pulling still works, without the water.

## LagoonDock 1.13

1. Settings › Widgets › **Apple Glass**: pick Clear, Frosted Dark, Frosted Light and Tinted. Every dock changes; **Undo** brings the old colours back. Move a window behind the dock: it should show through and move with it. Click another app: the glass must not go dull.
2. Open a widget's panel on a glass dock: it pours out as before, now made of glass.
3. Docks › Looks, with Coral on a dock: set **Light and dark** to Automatic, then switch your Mac between Light and Dark Mode.

## LagoonDock 1.12

1. Give one dock a look such as Coral. Settings › Widgets › Use the theme on **Every dock**, then pick a theme: that dock changes too. **Undo** brings Coral back.
2. Open the GitHub widget: scroll past five rows, search for a repository, and try **Failing**. It loads up to 300 in each list.
3. Right-click a clock at the wide size: there is no Style menu, because wide has one drawing. At medium, choose Flip, then **Use This Style in Every Dock**.

## LagoonDock 1.11
1. Pick Lagoon or Northern Lights: the light on the dock moves slowly. Settings › Docks › Appearance has a switch for it. It also stops in Low Power Mode and with Reduce Motion.
2. Right-click the clock, calendar, weather, Pomodoro, music, notes, battery or system widget and try each style.
3. Settings › General › Docks › **Keep docks out of screenshots and screen sharing**: turn it on, take a screenshot and share your screen in a call. The dock stays visible to you and is missing for everyone else.

## Detailed checklists
- [LagoonDock](apps/Harbor/README.md): docks, presets, previews, 92 widgets
- [Switchboard](apps/Switchboard/README.md): 24 steps
- [Dogear](apps/Dogear/README.md): ~30 areas
- [Vanish](apps/Vanish/README.md): 17 steps

Research and feature decisions for each app are in its `SPEC.md`.

## Reporting bugs
Note the app, the macOS version, what you did and what happened. Console.app output filtered by the app name helps most.
