# Vanish

Window-close (and, from v1.1, window-open) animations for macOS 14+ (Liquid Glass on macOS 26). Clean-room competitor to
Kapoof Pro by Inertia Projects. See [SPEC.md](SPEC.md) for research, architecture and roadmap.

## Get the build
Download `Vanish.zip` from the GitHub prerelease **nightly-Vanish** (built by CI from
`app/Vanish`). Unzip, **move `Vanish.app` to /Applications** (launch-at-login and permissions
behave badly from Downloads/App Translocation), then right-click ▸ Open the first time (ad-hoc
signed, not notarised).

## Morning test checklist
1. **First launch** – onboarding window appears; no Dock icon; ✨ (or ⚠︎) appears in the menu bar.
2. **Preview without permissions** – on the welcome page click Disintegrate / Burn / Shatter /
   Smoke: a sample window appears and vanishes with that effect and a synthesised sound.
3. **Accessibility** – "Open System Settings" ▸ enable Vanish ▸ return: the status pill turns green
   within ~1 s; menu bar icon becomes ✨.
4. **Screen Recording** – grant it, then press "Relaunch Vanish" if the pill stays orange.
5. **Close** – open a TextEdit / Finder window, wait 1 s, click the red button: the window
   disintegrates into dust with its real contents. Repeat with ⌘W.
6. **Every effect** – Settings ▸ Effects: click each tile (assigns it to Close), press ▶ to
   preview, then close a real window. Check Genie pours into the app's Dock icon.
7. **Random** – choose Random; untick some tiles' "In Random mix"; close several windows.
8. **Quit** – ⌘Q an app with a window open (default effect: Puff of Smoke).
9. **Minimize** – enable the Minimize card, press ⌘M (effect plays *after* the system animation).
10. **Duration** – drag the slider to 2.0 s and to 0.4 s; effects should slow down / speed up.
11. **Exclude** – Excluded Apps ▸ Add App ▸ TextEdit; closing TextEdit windows plays nothing.
12. **Reduce Motion** – System Settings ▸ Accessibility ▸ Display ▸ Reduce motion: closes now fade
    gently; try the "Turn effects off" option in General.
13. **Menu bar** – Pause Effects (icon turns to a moon, nothing animates), per-trigger submenus,
    Sound Effects toggle, Preview Close Effect.
14. **Launch at login** – toggle in General, check System Settings ▸ General ▸ Login Items.
15. **Without Screen Recording** – revoke it: closes still animate, but as a grey window silhouette.
16. **Multiple displays / full screen** – close a window on a second display and a full-screen
    window; the effect should play on the right screen.
17. **Dark mode / macOS 26** – settings cards use Liquid Glass on 26, material on 14–15.

## v1.1 test checklist
18. **Version** – Settings ▸ About shows 1.1.0.
19. **Metal status** – Settings ▸ General ▸ Rendering says "Ready on <your GPU>". If it shows
    an error instead, copy it into the bug report (effects still work, via Core Animation).
20. **GPU Disintegrate** – close a large window: it should break into fine dust (much finer than
    v1). Toggle "Use the GPU" off and compare with the Core Animation version.
21. **Melt** – choose Melt for Close and close a window: columns drip down to the bottom of the
    screen and fade. Repeat with the GPU toggle off (strip version).
22. **New effects** – in Settings ▸ Effects press ▶ on Ice Shatter, Confetti (colours should
    match the window), Bubble Pop, Paper Plane, Beam Up and Petal Scatter; then assign each to
    Close and close a real window. Paper Plane on Minimize should fly into the Dock.
23. **Random mix** – the new effects appear in the Random mix (ticked by default).
24. **Open effects** – Settings ▸ Effects ▸ "When a window opens": press ▶ on each of the 4
    tiles; switch it on, then open new Finder / TextEdit windows (⌘N). Expect the window to
    appear, then the effect to play over it; the end should hand over to the real window without
    a jump. Try a window on a second display and in a full-screen Space.
25. **Per-app effects** – Settings ▸ Per-App Effects ▸ Add App ▸ Safari; set Close to Burn.
    Safari windows burn, other apps keep the global effect. "Default" restores the global one.
26. **Precise ⌘W** – General ▸ Precise ⌘W snapshots: switch on. Type in TextEdit and press ⌘W
    immediately: the effect should show the last characters typed. ⌘W should still feel instant;
    type quickly after ⌘W in another app to check no keys are lost or reordered. If it switches
    itself off, the reason appears under the toggle.
27. **Robustness** – with Vanish running, revoke Accessibility in System Settings: typing and
    clicking must stay normal (the tap is torn down). Re-grant and confirm effects resume.
28. **Energy** – leave a window focused and idle for a minute: the screen-recording indicator
    should not flicker while you're not touching the Mac.
29. **Menu bar** – new "Window Open Effects" toggle.

## Known gaps / risks
- **Metal shaders compile at runtime** and could not be compiled on CI. If they fail, the status
  line in General ▸ Rendering shows the compiler message and everything falls back to Core
  Animation.
- **Open effects** show the real window for a split second before the effect (the window is never
  hidden). Windows whose content changes while the effect plays may jump slightly at the end.
- **Precise ⌘W** is an active key interceptor: if anything feels off, turn it off (default).
- **Re-grant permissions after each new build.** CI builds are ad-hoc signed, so every build has
  a new code signature and macOS may silently ignore the old grants. If nothing animates, remove
  Vanish from Accessibility and Screen Recording lists (–), re-add, relaunch.
- **Snapshot freshness.** The picture used is up to ~2 s old (rolling cache of the focused window).
  Clicking the red button captures a fresh one; ⌘W usually uses the cached one. Content typed in
  the last second before ⌘W may be missing from the animation.
- **Screen-recording indicator.** Periodic captures use ScreenCaptureKit; on newer macOS the
  privacy indicator may flicker in the menu bar. If it bothers you: General ▸ Snapshots ▸
  "Only on focus changes and clicks". macOS 15+ also re-asks for Screen Recording approval
  periodically.
- **Short gap.** The destroy notification arrives after the window is gone, so a frame or two of
  the background can flash before the overlay appears.
- **Minimize** cannot replace the system animation (no public API), so the effect replays after
  the genie/scale. Off by default.
- Windows that apps hide instead of destroying (some apps keep windows alive on close) do not
  trigger an effect. Windows of background apps that close by themselves are ignored on purpose.
- Quit effects for apps that take long to quit (e.g. save prompts) play late, at the windows' old
  positions. At most 3 windows animate per quitting app.
- Not yet tested on real hardware by the author (built on CI only). Effect tuning (particle counts,
  colours, timing) is first-pass and worth eyeballing.
- `_AXUIElementGetWindow` is a private (but widely used) API; fine for DMG distribution.

## Build
SwiftPM package, built by CI (`swift build -c release`, bundled with `scripts/bundle-app.sh Vanish`).
App icon: `python3 -I Tools/make_icon.py Support` regenerates `Support/AppIcon.icns`.
