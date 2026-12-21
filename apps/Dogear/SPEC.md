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
- Page archive (PDF/web archive) and reader view (Anybox, GoodLinks, Raindrop).
- Full-text search of page content; on-device AI summaries/tagging.
- Highlights and annotations (GoodLinks, Raindrop).
- Browser routing rules per tag (Shiori beta) and "Open with" defaults per collection.
- A floating bookmarks bar ("dock") like Anybox Anydock — consider integrating with Harbor instead.
- iOS companion reading the same sync folder via iCloud Drive.
- Spotlight indexing, Shortcuts/AppIntents, Raycast/Alfred extensions.
- Undo, ⇧-arrow range selection in the card grid, per-field sync merge, tombstone pruning.
- Sharing/public collections (needs a server).
