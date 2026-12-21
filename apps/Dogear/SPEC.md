# Dogear — product spec

Dogear is a native macOS bookmark manager by Inertia Projects. It is a clean-room competitor to
**Shiori** (AppitStudio, part of the Appit Bundle). Everything below comes from public web pages; no
competitor binaries were downloaded, decompiled or copied, and no names, icons or marketing copy are reused.

Distribution: direct DMG (not the Mac App Store), so no sandbox. Minimum macOS 14 (Sonoma).

---

## 1. What Shiori does (public information, Dec 2026)

Sources: shioriapp.io (product site), extrabar.app/docs/bookmarks (ExtraBar's docs for the built-in
Shiori panel), the Peerlist and PeerPush launch listings.

| Area | Shiori behaviour |
|---|---|
| Form factor | Menu-bar bookmark manager; also built into ExtraBar (opens with ⇧⌘B there). Global hotkey opens it; arrow keys + Return work without the mouse. |
| Saving | "Quick Save" / Quick Add button with keyboard shortcuts; defaults to the selected folder. Each bookmark: name, URL, optional description, one folder, several tags. |
| Organisation | Nested folders with custom names and **colours**, reordered by drag and drop. Tags with custom names and colours. **Pinned** bookmarks with a badge, listed first in the bar widget. |
| Saved Filters | Save any mix of tags, folders and search terms as a filter and reopen it in one click (paid tier). |
| Link Groups | Save a set of URLs and open them all together (paid tier). |
| Search | Instant search over name/URL/tags/description; filter by folder or tag. AI full-text search of page content is announced as a future paid add-on. |
| Bulk | Multi-select bookmarks and folders to move or delete. Copy URL, Open in Browser. |
| Trash | Deleted items go to a Recycle Bin you can restore from or empty. |
| Import / export | Import HTML or JSON (browser exports), plus Raindrop.io, Pocket and Pinboard exports, into a chosen folder; folder structure preserved. Export JSON, CSV or browser HTML. |
| Sync | Account-based server sync across Macs, offline changes queued, a "Data out of sync — Fix" flow. Requires sign-in to a Shiori account. Paid feature. |
| Browser routing (beta) | Rules that send bookmarks with a given tag to a specific Chrome profile. |
| Platforms | Mac app (DMG, macOS 12.4+), a web dashboard, Chrome/Firefox/Safari extensions; iOS/Android "coming soon". |
| Price | Lifetime licence (€49.99 list); part of the Appit Bundle. No free trial. |

Notable gaps in Shiori that Dogear targets: it needs an account and their server for anything beyond one
Mac; no automatic metadata previews are advertised; no duplicate or broken-link tools; no read-later
state; no notes beyond the description field; no visual (card) view.

## 2. Competitor features adopted

| Feature in Dogear | Borrowed from | Source |
|---|---|---|
| Three-pane native layout (sidebar · list · inspector), smart sidebar sections (All, Inbox/Unsorted, Today, Starred/Pinned) | **Anybox** — "Today, Starred, All and Inbox" smart folders, information-dense native lists, metadata sidebar | anybox.app; numericcitizen.me review |
| Per-collection icon (SF Symbol) and colour | Anybox (SF Symbol + colour per collection); Shiori (folder colours) | numericcitizen.me; extrabar.app docs |
| Quick Save that pulls the current browser tab | Anybox "Quick Save pulls the current browser tab's info" | anybox.app |
| Quick Find launcher, keyboard-only, open/copy | Anybox Quick Find; Shiori arrow-key navigation | anybox.app; peerlist listing |
| Card / List / Compact views | Anybox (Cards, List, Icons); Raindrop (Grid, Headlines, List) | anybox.app; raindrop.io |
| Copy as Markdown | Anybox and GoodLinks "copy as Markdown" | numericcitizen.me; goodlinks.app |
| Read Later state with an "Open Next" button (oldest unread first) | GoodLinks (unread/read, Starred), Pinboard (to-read) | goodlinks.app; makerstack Pinboard review |
| Duplicate finder with URL normalisation (http/https, www, trailing slash, tracking params, #fragment) | **Raindrop.io** Duplicates filter | help.raindrop.io/duplicates |
| Broken-link checker using Raindrop's "Default" rule (404/410 or a host that no longer resolves; timeouts and 5xx are ignored), shown as a sidebar filter and a badge, flags treated as hints | Raindrop.io Broken links | help.raindrop.io/broken-links |
| Search operators (`#tag`, `site:`, `in:`, `is:pinned`, `is:unread`) | Raindrop search by type/tag/domain; Pinboard tag-centric search | raindrop.io |
| Saved Filters = saved searches, shown in the sidebar | Shiori Saved Filters; Anybox Smart Lists | shioriapp.io; anybox.app |
| "Open all in collection" | Shiori Link Groups | extrabar.app docs |
| Trash with restore / empty | Shiori Recycle Bin | extrabar.app docs |
| Fast, no-clutter, scales to large libraries | Pinboard's reputation for speed | makerstack Pinboard review |

## 3. UI / UX decisions

* **Model the main window on Anybox** (best-rated native Mac bookmark app): a `NavigationSplitView`
  sidebar, a content list, and a right-hand `.inspector` with preview image, editable title, URL,
  description, note, tags, collection, pin/read-later toggles, dates and link status.
* **Sidebar sections:** Library (All, Unsorted, Pinned, Read Later, Recently Added), Collections
  (nested, with icon + colour, drop targets), Smart Filters, Tags (coloured dots), Maintenance
  (Duplicates, Broken Links), Trash. Each row shows a count.
* **Three views** switchable in the toolbar (and ⌘1/⌘2/⌘3): Cards (og:image previews), List (favicon,
  title, domain, tags, date), Compact (Table, the Pinboard-style dense view).
* **Keyboard first:** ⌘N new, ⇧⌘V add from clipboard, ⌘K Quick Find inside the app, global
  ⌃⌥D Quick Save (from browser) and ⌃⌥B Quick Find (both re-bindable in Settings › Capture),
  Return/double-click opens, ⌥⌘I toggles the inspector, ⌘⌫ moves to Trash, ⌘1/2/3 switch views.
* **Menu-bar popover** (Shiori's main surface): the current browser tab with a one-click Save, search,
  pinned bookmarks then recents.
* **Floating panels** for Quick Save and Quick Find (Spotlight-style, close with Esc, return focus to
  the browser).
* Native controls only, system accent colour, SF Symbols, light/dark automatic.

## 4. Architecture

* SwiftPM executable, SwiftUI + AppKit, no third-party packages.
* `Library` (Codable) holds bookmarks, collections, tag styles, saved filters and tombstones. Every
  record has a UUID and `modifiedAt`.
* Local store: `~/Library/Application Support/com.inertiaprojects.dogear/library.json`, written
  atomically with a 0.8 s debounce.
* **Sync (no CloudKit).** Ad-hoc signed builds cannot use CloudKit, and Shiori-style server sync
  needs an account backend. Dogear instead syncs through a folder:
  * Default folder: `~/Library/Mobile Documents/com~apple~CloudDocs/Dogear/` when iCloud Drive exists;
    any folder (Dropbox, Google Drive, Syncthing, a NAS) can be chosen instead; or sync off.
  * Each Mac writes **only its own file** `library-<device id>.json` (the Mac's name is stored inside). No two Macs ever write
    the same file, so iCloud/Dropbox "conflicted copy" files cannot happen.
  * Every Mac reads all peers' files (polled every 5 s and on app activation, iCloud placeholders are
    asked to download) and merges **per record**: newest `modifiedAt` wins; permanent deletions are
    tombstones (`deleted = true`) that beat older edits. Tombstones are kept (not pruned) in v1 so an
    offline Mac can never resurrect a deleted bookmark.
  * Local-only bookkeeping (open count, link-check result) does not bump `modifiedAt`, so it can't
    overwrite a real edit made on another Mac. Known limit: last-writer-wins is per bookmark, not per field.
  * Trash is a soft delete (`trashedAt`), so it syncs like any edit.
* Metadata: `URLSession` GET + lightweight HTML parsing of `<title>`, `description`, `og:*`,
  `twitter:*`, `<link rel=icon/apple-touch-icon>`; images cached in memory and in
  `~/Library/Caches/com.inertiaprojects.dogear/images/` (not synced; each Mac fetches its own).
* Browser capture: `NSAppleScript` asks Safari / Safari TP (`current tab`) or Chromium browsers
  — Chrome, Brave, Edge, Arc, Vivaldi, Opera, Chromium — (`active tab`) for URL + title. macOS asks the
  user once per browser (Automation permission). Firefox has no scripting: Dogear falls back to a URL on
  the clipboard, or the `dogear://add?url=…&title=…` bookmarklet (works in any browser).
* Global hotkeys: Carbon `RegisterEventHotKey` (no Accessibility permission needed).
* Launch at login: `SMAppService.mainApp`.

## 5. v1 scope (this build)

- [x] Save: global Quick Save hotkey (front browser tab), menu-bar popover save, ⌘N sheet, paste
      (⇧⌘V), drag & drop URLs onto the window or onto a collection/tag/Pinned/Read Later,
      `dogear://add` URL scheme + bookmarklet.
- [x] Automatic metadata: title, description, favicon, og:image, site name; "Refresh metadata".
- [x] Nested collections with icon + colour, tags with colours, pin, read later, notes.
- [x] Fuzzy search with operators, Saved Filters, Quick Find launcher.
- [x] Cards / List / Compact views, sorting, multi-select, bulk move/tag/pin/trash.
- [x] Import: Safari (Bookmarks.plist incl. Reading List → Read Later), Chrome/Brave/Edge/Arc/Vivaldi
      (`Bookmarks` JSON, all profiles), Netscape HTML (Raindrop/Pinboard/Pocket/browser exports),
      Dogear JSON, CSV. Export: HTML, JSON, CSV.
- [x] Duplicate finder, broken-link checker.
- [x] Folder sync (iCloud Drive default), Trash, launch at login, onboarding, settings.

## 6. Later

- Safari/Chrome extensions (needs a signed app + extension packaging).
- ~~Page archive and reader view~~, ~~full-text search~~, ~~on-device AI~~, ~~highlights~~ and
  ~~browser routing~~: done in v1.1 (§7).
- A floating bookmarks bar ("dock") like Anybox Anydock — consider integrating with Harbor instead.
- iOS companion reading the same sync folder via iCloud Drive.
- ~~Spotlight indexing~~ (v1.1), Shortcuts/AppIntents, Raycast/Alfred extensions.
- ~~Undo, ⇧-arrow range selection, per-field sync merge, tombstone pruning~~ (v1.1).
- Sharing/public collections (needs a server).

---

## 7. v1.1 (version 1.1.0, build 2)

### 7.1 What was added, and where the idea comes from

| Feature | Borrowed from | Notes |
|---|---|---|
| **Page archive**: when a bookmark is saved, a hidden `WKWebView` loads the page, keeps a `.webarchive` (`createWebArchiveData`) and the extracted article (`article.json`) in `Application Support/…/Archive/<bookmark id>/`. On by default (Settings › Reading); "Archive All Bookmarks" backfills. | **Anybox**, **GoodLinks** and **Raindrop** (permanent copies) and **Pinboard** (archival accounts) | Local to each Mac, not synced (size). Bookmarks that arrive from another Mac are archived on this Mac too when archiving is on. |
| **Saved copy opens after the link breaks**: inspector shows "Open Saved Copy" next to the broken-link warning; the reader has a Reader / Saved Page switch. | Raindrop (permanent copy for broken links), Pinboard | |
| **Reader view**: own readability heuristic (scores paragraph parents by text length and commas, discounts link-dense and boilerplate blocks, keeps article-like siblings), rendered in a separate window with serif/sans/mono, size, width, Auto/Light/Sepia/Dark. ⇧⌘R, launcher ⇧↩, context menu. | **GoodLinks** (reader window, themes), Safari Reader, **Readwise Reader** | Script is ES5, written from scratch, tested with jsdom. |
| **Full-text search**: plain words also match saved page text (ranked below title, tag, host and description matches; toggle in Settings › Reading); `text:word` matches page text only. Results are cached per query + library version. | **Raindrop** Pro full-text search, **Pinboard** archival search, Shiori's announced "AI full-text search" | |
| **Highlights**: select text in the reader → Highlight (⇧⌘H, last colour) or choose one of five colours; note per highlight; per-bookmark highlight pane; global **Highlights** sidebar item; inspector summary; Markdown export (per bookmark or all; copy or save). Anchored by text + 40 characters of context, so they survive re-rendering. | **GoodLinks** and **Raindrop** highlights, **Readwise** export format (a heading per source, a quote per highlight, notes under it) | Highlights sync (they are records in the library file). |
| **On-device AI** (macOS 26 + Apple Intelligence, off by default): one-line summary and 2–5 suggested tags (prefers existing tags) after save; "Summarize & Suggest Tags" on demand; optional auto-apply. Completely hidden on macOS 14/15. | Raindrop Pro AI suggestions, Anybox auto-tagging ideas, **Apple Foundation Models** | Plain-text prompt and parser (no `@Generable` macros, to keep the SwiftPM build simple). Summaries sync; suggestions stay on the Mac that made them. |
| **Browser routing**: "Open links in" per collection (inherited by sub-collections) and per tag (tag context menu), including Chromium profiles (Chrome, Brave, Edge, Vivaldi, Chromium; read from `Local State`). Collection rule wins over tag rule. | **Shiori** browser routing (beta, tag → Chrome profile) | Profiles open with `open -n -a <browser> --args --profile-directory=<dir> <urls>`. |
| **Undo/redo** (⌘Z / ⇧⌘Z) for edits (typing is coalesced per bookmark, 2 s), moves, tags, pin/read-later, trash/restore, add, merge duplicates, collection create/edit/move/delete. | Every native Mac app; Anybox | Permanent deletion stays final (tombstones are sticky). |
| **Range selection** in the card grid: ⇧-click from the anchor and ⇧-arrow keys (Finder-style anchor + cursor). | Finder, Anybox | |
| **Spotlight**: bookmarks are indexed with CoreSpotlight (title, site, description/summary, tags, collection, note); choosing a result opens the link. Toggle in Settings › Reading. | Anybox, GoodLinks (Spotlight), **Raindrop** (no) | |

### 7.2 Robustness pass on v1 (changes)

* **Toolbar attachment**: the main window is an AppKit `NSWindow` hosting SwiftUI with toolbar bridging. If one second after
  opening the window has no toolbar items, the content header now shows its own search field, view switcher, sort, add and
  inspector buttons (`FallbackToolbar`). The reader window uses no toolbar at all.
* **Quick Save / launcher focus**: both panels are reused, so `onAppear` focused the field only the first time. A focus token
  is bumped on every show and the field is focused after the panel became key.
* **Menu-bar popover refresh**: a `MenuBarExtra` window keeps its view alive, so `onAppear` ran once and the "current tab"
  card went stale. The view now refreshes whenever its own window becomes key, and clears the search.
* **AppleScript timeouts**: the first-time Automation consent dialog raced the script's 4 s timeout (error -1712). Capture
  now asks `AEDeterminePermissionToAutomateTarget` off the main thread first (no timeout, shows the dialog), then runs the
  script (5 s timeout). The menu-bar popover only reads the tab when permission is already granted, so it can't block.
  -600/-609 (browser quit) map to "no window".
* **Sync correctness**: a sync file that failed to decode (half-downloaded) was remembered as "seen" and skipped until it
  changed again; now only decoded files are remembered. Files with spaces (Dropbox/Drive conflict copies) are ignored.
  Evicted iCloud files count as peers. A Mac restored from another Mac's backup used to inherit its device ID (both would
  write the same file); the device ID is now regenerated when the hardware UUID changes. Quick Save's preview update
  (`bumpModified: false`) never synced in v1; changes are now stamped by what actually changed.
* **Atomic writes**: library and sync files were already written with `.atomic` (sync through `NSFileCoordinator`);
  archive files are too. The first v1.1 launch keeps `library-v1-backup.json` next to `library.json`.

### 7.3 Library / sync file format, version 2 (backward compatible)

`library.json` (local) and `library-<deviceID>.json` (sync folder, one per Mac, written only by that Mac) share the
`Library` schema; the sync file wraps it:

```
SyncFile { deviceID: String, deviceName: String, writtenAt: Date, appVersion: String? (v1.1+), library: Library }
Library  { formatVersion: Int (1 = v1.0, 2 = v1.1), bookmarks: [Bookmark], collections: [Collection],
           filters: [SavedFilter], tagStyles: [TagStyle], highlights: [Highlight] (v1.1+) }
Bookmark { id: UUID, url, title, summary, note: String, tags: [String], collectionID: UUID?, isPinned, isReadLater: Bool,
           faviconURL, imageURL, siteName: String?, createdAt, modifiedAt: Date, lastOpenedAt: Date?, openCount: Int,
           trashedAt: Date?, deleted: Bool, linkStatus: "unknown"|"ok"|"broken", lastCheckedAt, metadataFetchedAt: Date?,
           aiSummary: String (v1.1), fieldBase: Date (v1.1), fieldDates: {field: Date} (v1.1) }
Collection { id, name, parentID?, symbol (SF Symbol), color, sortIndex: Double, createdAt, modifiedAt, deleted,
             openWith: String? (v1.1), fieldBase, fieldDates (v1.1) }
TagStyle { name, color, modifiedAt, deleted, openWith: String? (v1.1), hasColor: Bool (v1.1, default true) }
Highlight (v1.1) { id, bookmarkID: UUID, text, prefix, suffix, note: String, color: "yellow"|"green"|"blue"|"pink"|"purple",
                   createdAt, modifiedAt: Date, deleted: Bool }
```

* Dates use `JSONEncoder`'s default encoding (seconds since 1 Jan 2001, a Double).
* A **live** bookmark is `deleted == false && trashedAt == nil`. Readers (Harbor's Bookmarks widget) should show only
  live bookmarks, may use `isPinned`, `title` (fall back to the host), `url`, `faviconURL`, `collectionID` and `tags`, and
  must ignore unknown keys. Several sync files describe the same library: merge by `id`, newest `modifiedAt` wins.
* **Per-field clocks**: a field's stamp is `fieldDates[name] ?? fieldBase`. Bookmark fields: `url, title, summary, note,
  tags, collection, pinned, readLater, preview` (favicon + image + site name), `trash, ai, deleted`. Collection fields:
  `name, parent, symbol, color, sortIndex, openWith, deleted`. A v1 file has neither key, so `fieldBase` decodes as
  `modifiedAt` and the record behaves exactly like v1's whole-record LWW. `modifiedAt` is still bumped on every edit, so
  v1 Macs keep working against v1.1 files.
* **Merge**: per field, the newer stamp wins. A bookmark or highlight tombstone (`deleted`) is sticky. Collection
  `deleted` is an ordinary field (collection deletion is undoable). Saved filters and tag styles stay record-level LWW.
  `openCount`/`lastOpenedAt` take the maximum; `linkStatus` is local.
* **Tombstone pruning**: at most every 6 h, a Mac removes tombstones deleted more than 30 days ago once every peer file
  in the folder has been read, was written after the deletion and doesn't hold the record alive. A peer that has not
  synced since blocks pruning (Settings › Sync offers "Forget…" for Macs silent for 30+ days). Tombstones older than
  30 days arriving from a v1 peer are not re-added.
* Not in the file: archives, page text, AI tag suggestions, Spotlight state, reader preferences.

### 7.4 Still later

- Code signing / notarisation / Sparkle / DMG (coordinator), Safari/Chrome extensions, Share extension, iOS app.
- App Intents / Shortcuts (needs Xcode metadata processing).
- Importing highlights from Dogear JSON backups (exported, but import only restores bookmarks), Readwise/Kindle import.
- Highlights on the saved web archive (only the reader text can be highlighted), PDF text extraction.
- Archive storage limits / per-collection archive rules; syncing archives.
- Background re-checking of archived pages for changes (Pinboard-style versions).
- Undo for permanent deletes and highlight edits.
