# Vanish — product & technical spec (v1)

Vanish is a direct-download macOS utility by Inertia Projects that plays an animation when a
window closes, minimises, or its app quits. It is a clean-room competitor to Kapoof / Kapoof Pro
(AppitStudio). Nothing was downloaded, decompiled or copied from Kapoof: every design decision
below comes from public marketing pages and general macOS knowledge. Vanish uses no Kapoof
names, icons, sounds or text.

Bundle id `com.inertiaprojects.vanish`, deployment target **macOS 14**, Liquid Glass styling on
macOS 26 (`if #available(macOS 26, *)`), not sandboxed (DMG distribution).

---

## 1. What Kapoof does (public info)

Sources: [Peerlist project page](https://peerlist.io/appitstudio/project/kapoof),
[cooldock.app bundle section](https://cooldock.app).

| Area | Kapoof (public claims) |
|---|---|
| Core | Replaces the close and minimize animations of real windows. Separate effect for close and for minimize, or keep the macOS default. |
| Free effects | Burn like paper, burst into confetti, pop like a bubble (close); fold into a paper airplane (minimize). |
| Pro effects | Black hole, ice shatter, melt, CRT power-off; themed packs "planned". |
| Library | An "Animation Library" previews effects on a sample window **before** permissions are granted. |
| Extras | Optional sounds; pause from the menu bar. |
| Permissions | Accessibility + Screen Recording; says it never records or saves anything; works offline once activated. |
| Requirements | **macOS 26 or later.** |
| Pricing | One-time purchase (~$4.99 launch / $7.99 basic); Pro price not public; part of the Appit Bundle ($114.99 / 1 Mac). |

## 2. Competitors and ideas adopted

| Source | What it does | Idea Vanish adopts |
|---|---|---|
| [Window Kickflip (Raycast extension)](https://www.raycast.com/0xdhrv/window-kickflip.md) | Captures the focused window with ScreenCaptureKit, plays a Core Animation flip in a temporary overlay; never moves the real window; snapshots stay in memory; synthesised sounds; skips if capture fails. | Same overall architecture (SCK snapshot → transparent overlay → CA animation), in-memory-only snapshots, **synthesised** sounds instead of recorded assets. |
| [Disintegrate (dbukowski)](https://www.github.com/dbukowski/Disintegrate) | Splits a layer into ~66 triangles that drift in one of 8 directions and fade. | Shatter effect splits the snapshot into jittered triangles (masked layers); disintegrate uses many tiles with directional drift. |
| Thanos-snap web/Flutter effects ([thanos_snap_effect](https://pub.dev/documentation/thanos_snap_effect/latest/), [21st.dev](https://21st.dev/@bart-krakowski/components/thanos-snap-effect.md)) | Dust-style dissolve sweeping across an element. | "Disintegrate" sweeps left→right with a dust-speck emitter riding the sweep front. |
| Compiz animation plugin ([Ubuntu community docs](https://help.ubuntu.com/community/CompositeManager/ConfiguringCompizPlugins?action=raw)) | Classic Linux close/minimize animations: Burn, Explode, Airplane, Beam Up, Magic Lamp (genie), Glide, Fade… plus a **Random** option and per-event effect choice. | Per-trigger effect choice (close / minimize / quit) and a **Random** mode with a user-curated random pool. |
| macOS Dock "poof" ([NSAnimationEffect.poof](https://developer.apple.com/documentation/appkit/nsanimationeffect/poof.md), deprecated in macOS 14; [RePoof](https://github.com/usagimaru/RePoof)) | The system poof cloud. | "Puff of Smoke" recreated from scratch with a CAEmitterLayer cloud burst (the system API is deprecated and the art is Apple's). |
| macOS genie minimize | Window pours into the Dock. | "Genie" effect that targets the app's real Dock icon (found via the Dock's AX tree). |

Where Vanish goes beyond Kapoof (as publicly described):
- Runs on **macOS 14+**, not 26-only.
- **Quit trigger** (animate an app's windows when it quits), not just close/minimize.
- **Random** mode with a pool you curate.
- **Per-app exclude list** (also stops snapshotting those apps — good for password managers).
- **Reduce Motion** respected by default (gentle fade, off, or ignore).
- Duration slider, launch at login, works without Screen Recording (silhouette fallback).
- All 8 effects in v1 (Disintegrate, Shrink & Fade, Genie, Burn, Shatter, Puff of Smoke, Black Hole, Power Off).

## 3. The hard problem: animating a window that is already gone

When an app closes a window, the window server removes it immediately. By the time any
observer is notified the pixels are gone. Vanish solves this in three layers.

### 3.1 Detecting closes (`Tracking/WindowTracker.swift`)
- One `AXObserver` per running app with `activationPolicy == .regular` (own process excluded).
  App element: `kAXWindowCreatedNotification`, `kAXFocusedWindowChangedNotification`.
  Each window: `kAXUIElementDestroyedNotification`, `kAXWindowMiniaturizedNotification`,
  `kAXWindowDeminiaturizedNotification`, `kAXMovedNotification`, `kAXResizedNotification`,
  `kAXTitleChangedNotification`. Run-loop sources are added in `.commonModes` so tracking keeps
  working during menu tracking and live resize.
- Every window gets a `WindowRecord` at registration time (AX frame, subrole, CGWindowID via the
  long-stable private `_AXUIElementGetWindow`). The destroyed element can no longer be queried,
  so everything needed later is captured up front and kept current on move/resize.
- `NSWorkspace` launch / terminate / activate / hide / unhide notifications attach observers to
  new apps, drop dead ones and suppress effects for hidden apps.
- AX messaging timeout is 0.4 s per app so a hung app can't freeze Vanish.

**Classification**
- Destroyed + app quitting (⌘Q seen within 3 s, or `isTerminated`) → *quit* (max 3 windows per app).
- Destroyed otherwise → *close*, only if the app is frontmost (or was within the last 1 s) or a
  close intent was seen in the last 2.5 s (prevents phantom effects for windows that background
  apps tear down silently).
- Miniaturized → *minimize*.
- App terminated with tracked windows not yet animated → *quit* for up to 3 most recently focused
  windows that have a snapshot — only if ⌘Q was seen, the app was active in the last 4 s, or one of
  its snapshots is < 30 s old (so updaters/helpers quitting in the background stay silent). Without
  Screen Recording, one silhouette plays instead.
- Skipped: minimised windows, hidden apps, non-standard windows (dialogs/sheets/panels — opt-in),
  windows smaller than 120×80 pt, excluded bundle ids.

### 3.2 Getting the pixels (`Tracking/SnapshotCapturer.swift`)
Two complementary sources:
1. **Rolling cache** of the focused window: captured with `SCScreenshotManager.captureImage`
   (`SCContentFilter(desktopIndependentWindow:)`, shadows ignored, cursor hidden) on focus change
   (+0.3 s), window creation (+0.6 s), move/resize/title change (debounced 0.4–0.5 s), and every
   2 s while it stays focused. So a snapshot ≤ ~2 s old exists whenever a destroy arrives.
   Memory cap: longest side 2200 px, at most 10 windows keep a snapshot (LRU by focus time).
2. **Intercept-time refresh** (`Tracking/InputMonitor.swift`): a CGEventTap (`.defaultTap`, never
   modifies or swallows events; needs only Accessibility) watches ⌘W / ⌘M / ⌘Q and left-mouse-down.
   Mouse-downs inside the top 60 pt of a tracked window are AX hit-tested; if the element's subrole
   is `kAXCloseButtonSubrole` / `kAXMinimizeButtonSubrole` a fresh capture fires immediately — the
   window only closes on mouse-up, so this snapshot almost always wins. ⌘W also triggers a capture
   but usually loses the race, so the cache covers it.
- If there is no snapshot at all (Screen Recording not granted, or a window never focused),
  Vanish draws a generic window silhouette (title bar + traffic lights, light/dark aware) so the
  effect still plays.
- Snapshots are never written to disk or sent anywhere.

Rejected for v1: an *active* event tap that holds ⌘W/close clicks until a fresh capture lands and
then re-posts them (fresher pixels, but a hung Vanish would block every close system-wide).
`CGWindowListCreateImage` is unavailable in the macOS 15+ SDK, so SCK is the only capture path.

### 3.3 Showing the effect (`Effects/OverlayController.swift`, `Effects/EffectRenderer.swift`)
- A borderless `NSPanel` (`.nonactivatingPanel`, clear background, no shadow,
  `ignoresMouseEvents`, `.statusBar` level so genie can travel over the Dock,
  `.canJoinAllSpaces/.fullScreenAuxiliary/.stationary`) covering the window's screen.
- A geometry-flipped root `CALayer` so AX/CGImage top-left coordinates map 1:1.
- Effects are pure Core Animation + `CAEmitterLayer` (no Metal in v1), built in one
  `CATransaction` and torn down by a timer after the effect's own reported length (≤ 6 s).
- At most 6 overlays at once (Option-click "close all" won't explode the GPU).

| Effect | Technique |
|---|---|
| Disintegrate | ~2200 tiles (cropped `CGImage`s sharing backing store), each drifting up-right with scale/rotation/fade, delayed by a left→right sweep; dust-speck emitter follows the sweep front. |
| Shrink & Fade | Single layer: scale 0.82, slight drop, fade. |
| Genie | 24–64 horizontal strips; per-keyframe funnel geometry (bottom strips bend first, then everything slides) toward the app's Dock icon (minimize → slot next to Trash). Falls back to bottom-centre of the screen. |
| Burn | Jagged `CAShapeLayer` mask climbing bottom→top, charred gradient band inside the image, glowing band at the edge, additive flame + spark emitters and a smoke emitter following the edge. |
| Shatter | Jittered grid split into ≤128 triangles (masked layers), white crack lines flash, then shards fly outward from an impact point under gravity with spin and fade. |
| Puff of Smoke | Window collapses to 20 % while a two-tone cloud emitter bursts for 0.13 s and expands. |
| Black Hole | ~700 tiles spiral into the centre (r·(1−t)^1.6, accelerating angle) while a procedurally drawn accretion disc grows and collapses. |
| Power Off | CRT: squash to a bright line, then to a dot, with a white flash layer. |

Sounds (`Effects/SoundEngine.swift`): synthesised at play time with `AVAudioEngine` (filtered
noise whooshes, crackle impulses, decaying glass partials, poof thump, falling black-hole sweep,
CRT blip). No audio files, nothing copyrighted.

## 4. UI / UX decisions
- **Menu-bar first, no Dock icon** (`LSUIElement`), like most top-rated Mac utilities (Bartender,
  Ice, CleanShot X, Raycast). ✨ icon → status, Pause/Resume, per-trigger effect submenus with
  Enabled toggle, Preview, Sound toggle, Settings…, Quit. Icon changes to ⚠︎ when Accessibility is
  missing and to 💤 (moon) when paused.
- **Settings window** with a System-Settings-style sidebar (`NavigationSplitView`): Effects,
  General, Excluded Apps, Sound, Permissions, About.
  - Effects page: three **trigger cards** (Close / Minimize / Quit, each with an on/off switch and
    its current effect) above an **effect gallery** grid. Clicking a tile assigns it to the selected
    trigger; ▶ previews instantly; each tile can be included in / excluded from the Random mix.
    Duration slider with hare/tortoise icons.
  - Cards use `.glassEffect` on macOS 26 and `.regularMaterial` on 14–15.
- **Previews need no permissions**: a sample window is rendered with `ImageRenderer`, shown, then
  vanished with the chosen effect (mirrors Kapoof's library, which is a strong first-run hook).
- **Onboarding** (4 steps): welcome with tap-to-preview effects → Accessibility (live status,
  numbered instructions, auto-advances status by polling every 1 s) → Screen Recording (optional,
  explains the silhouette fallback; Relaunch button because macOS often applies it only after a
  relaunch) → pick your close effect. Shown on first launch and whenever Accessibility is missing.
- **Reduce Motion**: default "gentle fade"; can be "off" or "ignore".
- **Launch at login** through `SMAppService.mainApp`.
- Settings persist as JSON in `~/Library/Application Support/com.inertiaprojects.vanish/settings.json`,
  decoded field-by-field so future versions never lose a user's settings.

## 5. v1 vs later

**v1 (this build)**
- Close / minimize / quit triggers, per-trigger effect or Random (curated pool).
- 8 effects, duration, synthesised sounds + volume, preview, exclude list, dialogs opt-in,
  Reduce Motion handling, menu bar, launch at login, onboarding, permission status page.

**Later**
- Metal particle renderer for true per-pixel dust and melt (CA tiles cap at ~2k).
- More effects: Confetti, Bubble pop, Paper airplane (minimize), Melt, Ice freeze, Beam up, Leaf spread.
- Open animations (window appear effects) — needs `kAXWindowCreatedNotification` + hide-until-ready trick.
- Per-app effect overrides (e.g. Safari always burns).
- Optional active interception for pixel-perfect ⌘W snapshots.
- Replacing the system minimize animation entirely (currently Vanish plays alongside it; macOS
  offers no public "none" option — recommend Dock ▸ Minimize using: Scale).
- Sparkle auto-updates, Developer ID signing + notarisation (keeps TCC grants across updates),
  licensing / Pro tier, App icon.
