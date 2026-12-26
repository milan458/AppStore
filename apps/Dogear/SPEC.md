# Savelark — product spec

Savelark is a native macOS bookmark manager by Inertia Projects. It is a clean-room competitor to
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

Notable gaps in Shiori that Savelark targets: it needs an account and their server for anything beyond one
Mac; no automatic metadata previews are advertised; no duplicate or broken-link tools; no read-later
state; no notes beyond the description field; no visual (card) view.

## 2. Competitor features adopted

| Feature in Savelark | Borrowed from | Source |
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
  needs an account backend. Savelark instead syncs through a folder:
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
  user once per browser (Automation permission). Firefox has no scripting: Savelark falls back to a URL on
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
      Savelark JSON, CSV. Export: HTML, JSON, CSV.
- [x] Duplicate finder, broken-link checker.
- [x] Folder sync (iCloud Drive default), Trash, launch at login, onboarding, settings.

## 6. Later

- ~~Safari/Chrome extensions~~: done in v1.3 (§9).
- ~~Share extension, Shortcuts/App Intents, PDFs, Kindle/Readwise import, page change checks~~: done in v1.2 (§8).
- ~~Page archive and reader view~~, ~~full-text search~~, ~~on-device AI~~, ~~highlights~~ and
  ~~browser routing~~: done in v1.1 (§7).
- A floating bookmarks bar ("dock") like Anybox Anydock — consider integrating with Harbor instead.
- iOS companion reading the same sync folder via iCloud Drive.
- ~~Spotlight indexing~~ (v1.1), ~~Shortcuts/AppIntents~~ (v1.2), Raycast/Alfred extensions.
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

See §8.5.

---

## 8. v1.2 (version 1.2.0, build 3)

### 8.1 What was added

| Feature | How it works |
|---|---|
| **Filing rules** (Settings › Automation; right-click › New Rule for …) | Conditions on website, link or title (contains, doesn't contain, is, starts with, ends with; all or any) → collection, tags, Read Later. Run on every save (panel, menu bar, paste, drop, `dogear://add`, Share menu, Shortcuts), not on imports. Top to bottom: the first match with a collection decides the collection, tags add up, a collection the user chose always wins. Rules about the title wait until the title was fetched. "Run on Existing Bookmarks" lists every change with a checkbox and applies them as one undo step; links already opened are not marked Read Later again. |
| **Rediscover** (sidebar) | Each ISO week, up to 7 links saved more than 7 days ago with `openCount == 0`. Fixed for the week; opening one, or reading it in the reader, removes it. "Not Now" hides it for 60 days, "Don't Suggest" for good. Leaves out broken links, books and anything with highlights. Weekly notification is off by default. |
| **Listen** (⌥⌘L, reader, inspector) | `AVSpeechSynthesizer` with the installed voices; text is cut into pieces of at most 500 characters. Pause, paragraph skip, seek, 0.75–2×, voice per language. Changing speed or voice continues at the current word. |
| **Tab sessions** (⇧⌘S, menu bar, sidebar) | AppleScript reads all windows of a Safari- or Chromium-type browser. Private Chromium windows are skipped; Safari doesn't expose which windows are private. Closing is a second step with its own confirmation, happens only after the session is on disk, and closes only tabs whose address is in the session. Reopens in the browser it came from. |
| **Highlight import** (Settings › Import & Export) | Kindle `My Clippings.txt` (several menu languages; replaced highlights are merged; notes are attached by location) and Readwise CSV. Goes to the bookmark with the same link or title, otherwise to a new one in the collection "Books". IDs are derived from the text, so importing twice, or on two Macs, adds nothing twice. JSON backups now restore highlights, sessions and rules too. |
| **Page change alerts** (right-click › Watch for Changes, inspector) | Opt-in per bookmark, on this Mac only. See 8.3. |
| **PDFs** (drop, File › Add PDF…, any link that serves a PDF) | The file is kept in the archive, its text is searchable and can be read aloud, and it opens in the reader window with highlights. PDFKit. Highlights are stored like all others (page + text + context); the file is never changed. Scanned PDFs without a text layer show but can't be searched or highlighted. |
| **Ask Your Library** (⇧⌘K, sidebar) | A question in plain words. Keywords are matched against titles, tags, notes, highlights and saved page text, weighted by rarity; up to 6 bookmarks are kept, or none when nothing is really about it. On macOS 26 with Apple Intelligence the on-device model writes an answer from their excerpts. Page text is passed as quoted material, apart from the instructions, and can't fake source numbers. An answer is shown only if it cites bookmarks that were retrieved; otherwise, and on other Macs, the matches are shown without one. |
| **Share menu extension** | "Save to Savelark" in the Share menu. Sandboxed, so it hands links to the app through `dogear://add`. |
| **Shortcuts actions** | Save Link, Find Bookmarks, Get Next Read Later Link, Show Collection. |
| **Collection links** | See 8.4. |

### 8.2 Share extension and Shortcuts without an Xcode project

v1.1 listed both as impossible with plain SwiftPM. The CI Mac has full Xcode, so `Support/bundle-extras.sh` does the two missing steps:

* It compiles `ShareExtension/` with `swiftc -application-extension` and the entry point `_NSExtensionMain`, builds the `.appex`, and
  signs it with its own sandbox entitlement (macOS refuses unsandboxed extensions). `scripts/bundle-app.sh` therefore signs apps that
  contain `Contents/PlugIns` without `--deep`, which would replace that entitlement.
* It emits the constant values of the App Intents types (`-emit-const-values`) and runs Apple's `appintentsmetadataprocessor`, which
  writes `Metadata.appintents`.

`Support/verify-bundle.sh` proves on every CI build that `pluginkit` registers the extension, that the actions are in the metadata, and
that the app starts and stays open. It can't prove how they behave in the Share menu or in the Shortcuts app.

### 8.3 Page change alerts: rules of politeness

At most one automatic check a day per page (or every 3 or 7 days), one page at a time, 5 s between pages and 60 s between pages of the same
site. Conditional requests (`ETag`, `If-Modified-Since`), no cookies, and a user agent that names Savelark. After a failure the wait doubles
up to 14 days, `Retry-After` is honoured, and after 8 failures in a row checking stops until "Check Now" (possible every 5 minutes).

Pages are compared as lines of visible text without menus, footers and scripts. "3 hours ago", clock times and view or comment counts are
ignored, as are moved lines. A page that suddenly loses 90 % of its text is treated as an error, not a change. Pages with almost no text
without JavaScript are read with the hidden web view instead. State: `Watch/watch.json` and `Watch/<bookmark id>.txt`.

### 8.4 Links for other apps (contract with Switchboard)

* `dogear://collection/<UUID>` shows the collection in the main window. The same address is the drag payload of a collection.
* `dogear://collection/<UUID>/open` opens all live bookmarks of the collection **and its sub-collections** (the same set as "Open All"),
  following the "Open links in" rules, and asks first when there are more than 10.
* An unknown collection opens the main window with a message.

### 8.5 Library file additions

`formatVersion` stays **2** because nothing existing changed. All additions are optional keys:

```
Library   { …, rules: [FilingRule], sessions: [TabSession], schemaMinor: Int (1 = v1.2) }
Bookmark  { …, resurfaceAfter: Date? }
Highlight { …, page: Int? (zero-based PDF page), location: String? ("Page 12 · Location 170–172") }
FilingRule { id, name, isEnabled, matchAll: Bool, conditions: [{id, field: "site"|"url"|"title", op, value}], collectionID?, tags,
             markReadLater, sortIndex: Double, createdAt, modifiedAt, deleted }
TabSession { id, name, browserID, browserName, windows: [{tabs: [{url, title}]}], createdAt, modifiedAt, deleted }
```

* A bookmark's `url` can now also be `file://…` (a PDF on that Mac) or `dogear://book/<key>` (an imported book).
* First v1.2 launch keeps `library-v1.1-backup.json`.
* Sync with v1.1 Macs: they ignore the new keys and leave them out of their own file. Rules and sessions merge per record (newest
  `modifiedAt`), so a file without them removes nothing. `resurfaceAfter` takes the later date. `page` and `location` are kept when a
  v1.1 Mac edits a highlight.
* Not synced: watched pages, this week's Rediscover picks, voices, PDFs and other saved pages.

### 8.6 Tests

`Tests/DogearTests` runs on every CI build of a branch: rules, merging with v1.1 files, parsers, diffing, scheduling, links, the store,
PDF text and anchoring, compiling the browser scripts, and the page watcher against a local web server. "[shots]" in a commit message also
draws the new screens into `shots/Dogear/` on `ci-results`.

### 8.7 Still later

- iPhone app, shared collections (left out on purpose). Firefox: the extension code already runs on the `browser` API; it needs a manifest with `background.scripts` and an add-on ID, and the helper has to accept that ID (Firefox passes it as the second argument).
- Highlights on the saved web page (only reader text and PDFs), text recognition for scanned PDFs, syncing archives and PDFs.
- Archive storage limits / per-collection archive rules.
- Undo for permanent deletes, highlight edits and imports.

---

## 9. v1.3 (version 1.3.0, build 4): browser extensions

### 9.1 What they do

One code base (`Extension/src`, Manifest V3, plain JavaScript, no libraries) for Chrome, Edge, Brave, Arc, Vivaldi and Safari.

* **Popup** (button or ⌥⇧D): title, collection, tags with suggestions, note, Read Later. Says when the page is already saved, updates it, and shows
  it in Savelark.
* **Right-click**: "Save Link to Savelark" and "Save Selection as Savelark Highlight" (with 40 characters of context; makes the bookmark if needed).
* Permissions: `activeTab`, `contextMenus`, `nativeMessaging`, `scripting`, `storage`. No access to websites, no network requests, no analytics. The
  "already saved" check happens only when the popup opens.

### 9.2 How they reach the app

```
Chromium:  extension → Contents/Helpers/DogearBridge (native messaging) ─┐
Safari:    extension → DogearSafari.appex (sandboxed handler) ──────────┴→ Bridge/requests → Savelark → Bridge/replies
```

* The **mailbox** (`Bridge/` next to the library, readable only by the user) holds one small JSON file per message. Files rather than a socket or
  port: a save survives when Savelark isn't running, and no web page can reach it. Savelark writes the library before it confirms a save.
* When no answer comes within 0.6 s, the helper starts Savelark through `dogear://wake`, without opening its window. After 15 s a save is reported as
  waiting; it stays in the mailbox. When there is no helper at all, the extension keeps the save in the browser (up to 200) and sends it later. Every
  outcome is shown.
* **Connecting** a browser (Settings › Capture › Browser extension) writes `NativeMessagingHosts/com.inertiaprojects.dogear.json` into that
  browser's support folder; disconnecting deletes it. Only installed browsers are offered. Refused while the app runs from macOS's temporary
  location (not yet moved to Applications). Arc's folder is not documented by its makers.
* **Untrusted input**: only listed extension IDs; at most 256 KB per message; only http(s) addresses without passwords; unknown actions refused; control
  characters removed, texts, tags and context cut to size. A save of a known page without "update" only adds, never replaces.

### 9.3 Safari

`DogearSafari.appex` is a Safari Web Extension built like the Share extension (§8.2). Its sandbox has one exception,
`temporary-exception.files.home-relative-path.read-write` for the `Bridge` folder. It needs no provisioning profile or App Group, so it also works
ad-hoc signed, but the Mac App Store normally doesn't accept it.

* **Ad-hoc signed** (nightly builds): Safari shows it only after Develop › Allow Unsigned Extensions, which Safari resets when it quits.
* **Developer ID and notarized**: works like any other extension, from Safari 18.4. The signed workflow has to use this branch's
  `scripts/bundle-app.sh` hooks together with its own `SIGN_IDENTITY`; `Support/bundle-extras.sh` already signs the extensions and helper with it.

### 9.4 Tests

* `Extension/tests/run.cjs`: real Chromium with the unpacked extension, its shortcut, and the real helper; the Mac app is played by a small script. Run by hand on
  Linux: `xvfb-run -a node Extension/tests/run.cjs <DogearBridge> [screenshot folder]` with a window manager running.
* `Support/verify-bridge.py` (every CI build): the bundled helper against the real app, also when the app is closed.
* `Support/probe.swift` (every CI build): a process with exactly the Safari extension's sandbox reaches the mailbox and can't read the library.
* `BridgeTests`, `MacBridgeTests`: validation, mailbox, what the app does with each message, connecting and disconnecting.
* Not testable in CI: the extension inside Safari itself.

### 9.5 Publishing

See `Extension/store/PUBLISHING.md` (ID handling, order of steps), `LISTING.md` and `PRIVACY.md`. Nothing has been submitted.

---

## 10. v1.4 (version 1.4.0, build 5): Savelark, the first public release

* **Name**: Savelark. Everything a person sees changed. Kept: bundle ID, data folder, library and sync format, native messaging host, module and
  folder name, `dogear://` (contract with Switchboard; `savelark://` does the same). The default sync folder stays `Dogear` where it exists.
* **Licence** (`Core/License.swift`, `UI/LicenseSettingsView.swift`): $19.99 for 2 Macs, $29.99 for 4, $39.99 for 6, paid once, all 1.x updates. No trial, 7-day
  refunds. Dodo Payments sells it and checks keys through public endpoints, so no secret is in the app. Rechecked after 30 days, then 30 more days offline.
* **What needs it**: everything that adds to the library (`AppState.canSave()`): shortcut, menu bar, New Bookmark, clipboard, drops, PDFs, sessions,
  imports, Shortcuts, links, browser extensions. **Never blocked**: reading, search, editing, sync, export.
* Browser extensions get `locked` instead of a save, and keep it in the browser until there is a licence.
* **Test builds** have `LicenseTesting` in Info.plist: unlocked, Dodo's test mode, no updates. The release workflow removes it.
* **Updates** (`Core/Updates.swift`): Sparkle, only with `SUPublicEDKey`, which the release workflow adds. Feed: `savelark-releases/…/appcast.xml`.
* **Chrome extension**: hidden as "Coming soon" in releases until it is in the store (`BrowserExtensionSettings`); then add its ID to `Bridge.extensionIDs`.
* **Releasing**: raise both version numbers in Info.plist, write `RELEASE_NOTES.md`, push `app/Dogear--rehearsal--signed` to try, then the tag `savelark-vX.Y.Z`.
