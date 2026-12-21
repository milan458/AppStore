# Vanish — product & technical spec (v1, v1.1)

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


---

## 6. v1.1 (version 1.1.0, build 2)

v1.1 was written without running v1 on a real Mac, so every change is additive where possible
and guarded by a fallback. Everything new is off by default except the new effects themselves
and the Metal renderer (which falls back to Core Animation on any error).

### 6.1 Robustness pass on v1 (what changed and why)
| Area | v1 behaviour | v1.1 change |
|---|---|---|
| Event tap | Active (`.defaultTap`) tap on the **main** run loop. An active tap blocks delivery until its callback returns, so any main-thread stall (building ~2,000 effect layers, a slow AX call) delayed every key press and click system-wide. | Tap moved to its own thread (`EventTapThread`, `Tracking/InputMonitor.swift`). The callback only reads a few fields and returns; work is dispatched to main. Also handles key-up/flags for the ⌘W hold. |
| Accessibility revoked while running | Services stayed up (dead observers, live tap). | `startServicesIfPossible` now stops the tap and tracker when AX goes away. |
| AX timeouts | Only the app element had a 0.4 s timeout; window elements used the 6 s system default, and `AX.element(at:)` changed the *global* timeout as a side effect. | Global timeout set once to 0.5 s at start; every window element gets 0.4 s. A hung app can no longer freeze Vanish for 6 s. |
| AXObserver lifecycle | If `AXObserverAddNotification` failed right after launch (app not ready) the app was never observed. | Checks the result; retries with backoff (1, 2, 4, 8, 16 s). Observer bookkeeping cleaned on terminate/stop. |
| Leaked records | A missed destroyed notification left a record (and its snapshot) forever. | Every 15 s, records whose element is invalid or whose app has no observer are pruned (stops probing an app after its first timeout). |
| `windowID == 0` | `_AXUIElementGetWindow` can fail while a window is being set up; v1 then never captured it. | Retried at capture time. |
| Snapshot cache memory | ≤ 10 snapshots up to 2200 px (worst case ~120 MB). | ≤ 8 snapshots **and** ≤ 96 MB total, LRU by focus; the snapshot just taken is never evicted; snapshots of newly excluded apps are dropped at once. |
| CPU of the 2 s refresh | Captured the focused window every 2 s regardless. | Skips while there has been no keyboard/mouse/trackpad input since the last capture (up to 20 s), doubles the interval in Low Power Mode, triples it under serious thermal pressure and stops at critical; skips hidden apps. Captures already in flight for a window are shared (no duplicate ⌘W captures). |
| Multi-display Genie | Target on another display → strips flew off-screen and were clipped. | Pours into the bottom centre of the window's own display instead. |
| Retina | Burn's shape mask had no `contentsScale` (soft edge on Retina). | Set. |
| Overlay structure | Canvas sublayer added directly to the content view's layer. | Container view with a canvas host subview, so the MTKView sibling stacks predictably. |
| Settings decoding | `randomPool` decoded as `[EffectKind]`: one unknown effect (settings from a newer build) threw away the whole pool. | Decoded as strings and filtered. New effects join an existing Random mix once (`effectsVersion`). |

Reviewed and left as is: the flipped canvas geometry (`isGeometryFlipped` on the canvas, CGImage crops in top-left pixel space, AX→Cocoa conversion through the primary screen's height) is consistent; overlay level `.statusBar` with `.canJoinAllSpaces + .fullScreenAuxiliary + .stationary` is right for full-screen Spaces; a window spanning two displays still animates only on the display that holds its centre.

### 6.2 Metal renderer (`Effects/MetalRenderer.swift`)
- Shaders are compiled at runtime from a source string with `device.makeLibrary(source:options:)`
  (asynchronously, 0.5 s after launch). Until they are ready, or if compilation or a GPU frame
  fails, effects use the Core Animation versions. Status (and any compiler error) is shown in
  Settings ▸ General ▸ Rendering; the GPU can be switched off there.
- The snapshot is uploaded as a premultiplied RGBA8 sRGB texture. An `MTKView` (sized to the
  effect's region only, transparent `CAMetalLayer`) sits above the CA canvas in the overlay; the
  still "cover" is removed after the first GPU frame completes, so there is no gap.
- **Particle pipeline**: instanced quads, one per N×N pixel block (N chosen so there are at
  most **100,000 particles**), positions computed analytically in the vertex shader from time and
  an integer hash (no compute pass, no per-frame buffers). Used by **Disintegrate** (left→right
  sweep, up-right drift with turbulence, spin, shrink, fade) and by **Materialise** (the same
  played backwards, for open animations).
- **Melt pipeline**: one quad from the window's top to the bottom of the screen; the fragment
  shader shifts each column down by a noise-driven, accelerating drip, stretches it, adds a
  small wobble and fades out.
- Core Animation fallbacks kept: v1 tile Disintegrate; a strip-based Melt.

### 6.3 New effects (all have previews in the Settings gallery and synthesised sounds)
| Effect | Technique | Idea source |
|---|---|---|
| Melt | Metal per-pixel drip (CA strips fallback) | Kapoof Pro's "melt" (public feature list); classic "screen melt" demo effect |
| Ice Shatter | Frost texture + icy tint fade in on each shard, crack flash, shards fall with gravity, ice glitter burst | Kapoof Pro's "ice shatter"; v1 Shatter geometry |
| Confetti | Window pops while a `CAEmitterLayer` bursts confetti in the window's own dominant colours (16×16 downsample, bucketed, vivid-boosted, topped up with a party palette) | Kapoof's "burst into confetti" |
| Bubble Pop | Window squashes into a circle (bounds + corner radius), wobbles under an iridescent sheen, pops with a ring and droplets | Kapoof's "pop like a bubble" |
| Paper Plane | Halves fold in 3D, the sheet becomes a dart-shaped plane (snapshot masked), which flies a curved path with a trail into the app's Dock icon | Kapoof's paper-airplane minimize; Compiz "Airplane" |
| Beam Up | Window energises (glow, sparkles), squeezes into a column of light and rises off screen inside a light beam | Compiz "Beam Up" |
| Petal Scatter | ~380 tiles become leaf/petal shapes (two rounded corners), tint to petal colours and blow away with sway and flutter; real petals gust through | Compiz "Leaf Spread"; sakura-wind effects |

### 6.4 Open animations (`Effects/AppearController.swift`, off by default)
- Trigger: `kAXWindowCreatedNotification` (or the first focus of a window registered < 1 s
  earlier), only for the frontmost app or one launched in the last 10 s, at most 2 per app per
  second, skipped under Reduce Motion unless "Play effects anyway".
- The real window is never hidden or moved. After 0.12 s Vanish captures the new window **and
  what is behind it** (`SCContentFilter(display:excludingWindows:)` with that window and Vanish's
  own overlays excluded, a 40 pt margin so the shadow is covered too). It then covers the area
  with that background and plays the appear effect of the snapshot on top; the cover fades out
  over the last 30 % so the real window (and its shadow) takes over. Skipped if the capture is
  not ready within ~1.2 s or the window moved/resized meanwhile; if the background capture fails,
  a glow-only variant plays.
- Effects: Fade & Scale, Unfold (reverse CRT from a bright line), Materialise (GPU reverse dust,
  CA flying tiles fallback), Random. Previews in Settings ▸ Effects use a sample window.

### 6.5 Per-app effect overrides
`appOverrides: [AppEffectOverride]` (bundle id + optional close / minimize / quit choice).
`choice(for:bundleID:)` uses the app's override, else the global choice. Settings ▸ Per-App
Effects shows a table (app, three pickers with "Default (…)", remove), apps added from running
apps or /Applications. Choosing an effect previews it. Trigger on/off stays global.

### 6.6 Precise ⌘W capture (experimental, off by default)
The tap (on its own thread) swallows a ⌘W key-down, queues any key events that follow, asks the
main thread for a fresh snapshot, and re-posts the queued events in order (marked with
`eventSourceUserData` so the tap lets them through) as soon as the snapshot lands.
Safety: a watchdog timer on the tap thread releases the events after **80 ms** regardless, and
after 60 ms if the main thread hasn't picked the hold up; a third check releases on the next
event after 240 ms. Hold mode switches itself off for the session after a system
`tapDisabledByTimeout` or three late snapshots in a row (Settings shows why, with "Turn Back
On"). Never holds for excluded apps, for Vanish itself, or without Screen Recording. The risk is
documented next to the toggle.

### 6.7 Still later
- Replacing the system minimize animation (no public API; Vanish still plays after it).
- Open animations that hide the real window until the effect is ready (rejected: the spec
  forbids touching the real window; the current approach can show the window for ~0.15–0.3 s
  before the effect).
- More GPU effects (Burn and Black Hole per pixel), themed effect packs, per-app open effects,
  sound packs / custom sounds.
- Sparkle updates, Developer ID signing + notarisation, licensing / Pro tier (coordinator).
