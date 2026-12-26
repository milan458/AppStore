# Savelark

A native macOS bookmark manager by Inertia Projects. It saves the current browser tab with one shortcut, finds anything with fuzzy search, organises links into nested collections and tags, and syncs through iCloud Drive or any other synced folder. Since v1.1 it also keeps a copy of each page, opens it in a clean reader with highlights, searches page text, and can summarise and tag links on-device. v1.2 adds filing rules, a weekly pick of forgotten links, reading aloud, tab sessions, Kindle/Readwise highlights, page change alerts, PDFs, questions to your own library, a Share menu item and Shortcuts actions. v1.3 adds extensions for Chrome (and Edge, Brave, Arc, Vivaldi) and Safari. Product decisions are in [SPEC.md](SPEC.md) (§8 for v1.2, §9 for v1.3).

v1.4 is the first public release: the app is now called **Savelark**, saving needs a licence, and releases update themselves (§10). The folder, module, bundle ID, data folder and `dogear://` links keep the old name.

Version: **1.4.0 (build 5)**.

- Bundle ID: `com.inertiaprojects.dogear`. Requires macOS 14 or later. Distributed as a direct download, not sandboxed.
- Build: GitHub Actions (`app/Dogear` branch). The zip is attached to the `nightly-Dogear` prerelease.
- Data:
  - Library: `~/Library/Application Support/com.inertiaprojects.dogear/library.json`
  - Image cache: `~/Library/Caches/com.inertiaprojects.dogear/images/`
  - Saved pages (v1.1): `~/Library/Application Support/com.inertiaprojects.dogear/Archive/<bookmark id>/` (`page.webarchive` or `page.pdf`, `article.json`). Not synced.
  - Messages from browser extensions (v1.3): `Bridge/` in the same folder, normally empty.
  - Watched pages (v1.2): `Watch/` in the same folder. Not synced.
  - First v1.1 launch keeps the v1 library as `library-v1-backup.json`; first v1.2 launch keeps `library-v1.1-backup.json`.
  - Sync files (when sync is on): `library-<device>.json` in the chosen folder. The default folder is `iCloud Drive/Savelark/`, or `iCloud Drive/Dogear/` when that already exists.

## First run

1. Download `Savelark.zip` from the `nightly-Dogear` release and unzip it. The build is ad-hoc signed, so right-click the app › **Open** the first time. If macOS still refuses, run `xattr -dr com.apple.quarantine Savelark.app`.
2. Onboarding has six steps: welcome, licence, shortcuts and a browser test, sync, import, and launch at login.

## Test checklist

**Capture**
- [ ] In Safari, open a page and press **⌃⌥D**. macOS asks once to allow Savelark to control Safari: allow it. The Quick Save panel should show the page title and a preview, and Return saves it. A "Saved to Savelark" toast appears.
- [ ] Repeat in Chrome, Arc, Brave and Edge. Each one asks for its own automation permission.
- [ ] Press ⌃⌥D on a page that is already saved. The panel should say "Already saved — this updates it".
- [ ] Press ⌃⌥D while Finder is frontmost with a URL on the clipboard. The clipboard URL should be prefilled.
- [ ] Firefox frontmost: the panel should explain the bookmarklet. Then copy the bookmarklet from Settings › Capture, add it to Firefox and click it. The Quick Save panel should open.
- [ ] Menu bar icon: the popover should show the current tab with a **Save** button, plus search and pinned/recent links.
- [ ] In the main window:
  - ⌘N opens the New Bookmark sheet, prefilled from the clipboard.
  - ⇧⌘V adds every link on the clipboard.
  - Dragging a URL from a browser address bar onto the window adds it.
- [ ] Open `dogear://add?url=https://apple.com&title=Apple` in Safari. The Quick Save panel should open.

**Metadata**
- [ ] New links get a title, description, favicon and og:image within a few seconds.
- [ ] Inspector › ↻ refreshes the metadata.

**Organise**
- [ ] Create a collection (⇧⌘N or the "+" next to Collections), choose an icon and colour, and create a sub-collection.
- [ ] Drag a bookmark card or row onto a collection, a tag, Pinned, Read Later or Trash in the sidebar.
- [ ] Drag a collection onto another collection to nest it. Drag it onto "All Bookmarks" to move it back to the top level.
- [ ] Edit title, link, description, tags (autocomplete), note, pin and read later in the inspector. Changes should persist after quitting.
- [ ] Tag context menu: rename, colour, remove.
- [ ] Collection context menu: Open All Links, Edit, Delete. Deleting a collection moves its bookmarks to Unsorted.
- [ ] Multi-select (⌘-click or ⇧-click in the grid, or the list/table selection). The inspector switches to bulk actions.
- [ ] Trash: Restore, Delete Permanently, Empty Trash.

**Find**
- [ ] Search with `swift`, a typo-ish fuzzy query, `#tag`, `-#tag`, `site:github.com`, `is:later`, `is:pinned`, `in:<collection>` and `"exact phrase"`.
- [ ] Save a search (the "Save Search…" button appears while searching). It should appear in the sidebar.
- [ ] Press **⌃⌥B** anywhere to open the launcher, then check:
  - Typing filters the results.
  - ↑/↓ moves the selection and ↩ opens the link.
  - ⌥↩ opens it in the background.
  - ⌘↩ shows it in Savelark.
  - ⌘1–9 opens the nth result.
  - ⌘C copies the link and ⇧⌘C copies it as Markdown.
  - Esc clears the query, then closes the launcher.
- [ ] View modes: Grid, List and Compact (⌘1/⌘2/⌘3). Sort menu.

**Import / export** (Settings › Import & Export, or onboarding)
- [ ] **From Safari**:
  - Without Full Disk Access you should see the explanation and buttons.
  - Grant access, relaunch and import. Reading List items should arrive marked Read Later.
- [ ] From Chrome, Brave, Edge and Arc. Folders should become collections. With several profiles, each profile becomes a sub-collection.
- [ ] From a file: Safari's or Chrome's exported HTML, Pinboard JSON, Raindrop CSV, Savelark JSON. Re-importing the same file should skip duplicates.
- [ ] Export HTML, then import it into Safari or Chrome. Folders should be preserved.

**Maintenance**
- [ ] Add the same link twice (for example `https://www.x.com/a/` and `http://x.com/a?utm_source=y`). Check that:
  - It is listed under Duplicates.
  - **Merge** keeps the oldest copy and combines the tags.
- [ ] All Bookmarks › **Check Links**: a link to a 404 page (for example `https://apple.com/thispagedoesnotexist`) and a dead domain should appear under Broken Links.

**Sync** (two Macs, or one Mac and a manual copy)
- [ ] Turn sync on with the same folder on both Macs. Add, edit and delete on Mac A; it should appear on Mac B within about 10 s, plus iCloud upload time.
- [ ] Edit the same bookmark on both Macs. The later edit should win.
- [ ] Settings › Sync should list the other Mac and its bookmark count.

**System**
- [ ] Launch at login: toggle it in Settings › General and check System Settings › General › Login Items.
- [ ] Hide the Dock icon. The app keeps running from the menu bar, and the shortcuts still work.
- [ ] Settings › Capture: re-record both shortcuts and check that the new ones work. Picking a combination another app already uses should show a warning.

## v1.1 test checklist

**Upgrade from v1** (do this first, with a v1 library that has bookmarks, tags and collections)
- [ ] Launch v1.1. Everything from v1 is still there, and `library-v1-backup.json` appears next to `library.json`.
- [ ] If you sync two Macs, update only one at first. Edits on either Mac still reach the other (v1 and v1.1 can share a sync folder).

**Robustness fixes**
- [ ] The main window shows the toolbar (search field, Grid/List/Compact, sort, +, inspector). If the toolbar is missing, the same controls appear above the list; please report which one you see.
- [ ] Press ⌃⌥D, Esc, then ⌃⌥D again: the cursor is in the Tags field (or the Link field when empty) both times. Same for ⌃⌥B: you can type immediately every time.
- [ ] Reset Automation permission (`tccutil reset AppleEvents com.inertiaprojects.dogear`), then press ⌃⌥D in Chrome. The macOS dialog appears; take 10+ seconds before clicking OK. The Quick Save panel then shows the tab (v1 timed out here).
- [ ] Open the menu-bar popover in Safari, close it, switch to a different tab or browser, open it again: the "Current tab" card shows the new tab and the search box is empty.

**Reader view and saved pages**
- [ ] Save an article (e.g. a blog post or news story). After a few seconds the inspector's **Saved Page** row shows the word count and **View**.
- [ ] ⇧⌘R (or right-click › Open in Reader, or ⇧↩ in the launcher) opens the reader window: clean text, title, site and reading time.
- [ ] Text size popover (Aa icon): size, Serif/Sans/Mono, Auto/Light/Sepia/Dark and width change live, without losing your place.
- [ ] Switch to **Saved Page**: the full page appears. Turn off Wi-Fi: Saved Page still loads.
- [ ] Links in the reader open in your browser.
- [ ] A page with no article (e.g. a web app) shows "No article text found" with Try Again, Show Saved Page and Open in Browser.
- [ ] Settings › Reading: turn off "Save a copy…"; new bookmarks are no longer archived (the reader still works on demand). "Archive All Bookmarks" fills in old ones; "Delete All Saved Pages…" empties the folder.
- [ ] Bookmark a page, then edit its link to a 404 URL and run **Check Links**: the inspector's broken warning offers **Open Saved Copy**. (Editing the link re-archives, so save a working copy first, or test with a page you know will disappear.)

**Full-text search**
- [ ] Search a word that appears only in an archived article's body (not its title): the bookmark is found, below bookmarks with that word in the title.
- [ ] `text:word` finds only page-text matches. Turning off "Search the text of saved pages" in Settings › Reading stops plain words from matching page text.

**Highlights**
- [ ] In the reader, select text and press ⇧⌘H: it turns yellow and appears in the right-hand pane. Use the Highlight menu for other colours.
- [ ] Add a note, change the colour in the pane, delete one. Close and reopen the reader: highlights are where they were.
- [ ] Click a highlight in the page: the pane scrolls to its card.
- [ ] Sidebar › **Highlights** lists all highlights grouped by bookmark; search filters them; double-click opens the reader at that highlight.
- [ ] Export: pane › share icon › Copy as Markdown / Export Markdown…, and Highlights › Export for all. Paste into a Markdown editor: one heading per bookmark, quotes and notes.
- [ ] With sync on, a highlight made on Mac A appears on Mac B (B must have its own saved copy to show it in the page; the list shows it either way).

**On-device AI** (macOS 26 with Apple Intelligence only; on macOS 14/15 there is no AI section in Settings and no AI menu items)
- [ ] Settings › Reading › Apple Intelligence: turn on "Summarize and suggest tags". Save a new article: within ~10–40 s the inspector shows a one-line **Summary** and purple suggested tags under Tags; clicking one adds it.
- [ ] Turn on "Add suggested tags automatically" and save another: tags are added directly.
- [ ] Right-click › Summarize & Suggest Tags works on older bookmarks. Turn the feature off: nothing runs on save.

**Browser routing**
- [ ] Edit a collection › "Open links in" › pick a browser (or "Chrome – Work" if you have several Chrome profiles). Opening a link from that collection (double-click, Open All, launcher, menu bar) uses that browser/profile. Sub-collections inherit it.
- [ ] Right-click a tag › Open Links In › pick a browser. Bookmarks with that tag (and no collection rule) open there.

**Undo, selection, Spotlight**
- [ ] ⌘Z / ⇧⌘Z (Edit menu shows the action name) after: editing a title, moving to a collection, adding a tag, pinning, moving to Trash, restoring, adding a bookmark, deleting a collection (its bookmarks return to it).
- [ ] Grid: click a card, ⇧-click another: the range between them is selected. ⇧→ / ⇧↓ extend from the first card; plain arrows move a single selection.
- [ ] Spotlight (⌘Space): type a bookmark's title: it appears under Savelark; Return opens the link. Turning off "Show bookmarks in Spotlight" removes them.

**Sync (v1.1)**
- [ ] On Mac A edit a bookmark's **title**, on Mac B edit the same bookmark's **note** before they sync: after syncing, both Macs have both changes (v1 kept only one).
- [ ] Permanently delete a bookmark on Mac A while Mac B is offline, then edit it on B: it stays deleted on both after sync.
- [ ] Settings › Sync lists other Macs; a Mac silent for 30+ days shows **Forget…**.

## v1.2 test checklist

**Upgrade** (do this first)
- [ ] Launch v1.2 over a v1.1 library: everything is still there, and `library-v1.1-backup.json` appears next to `library.json`.
- [ ] With sync on and one Mac still on v1.1: edits travel both ways, and rules and sessions stay on the v1.2 Mac.

**Filing rules** (Settings › Automation)
- [ ] Add a rule: website is `github.com` → a collection and a tag. Save a GitHub page with ⌃⌥D: it lands there, and the toast names the collection.
- [ ] Save another GitHub page and choose a different collection in the panel: your choice wins, the tag is still added.
- [ ] A rule on the **title** works for a link pasted with ⇧⌘V (it applies a moment later, when the title arrives).
- [ ] Run on Existing Bookmarks…: the list shows what would change, unticked rows are left alone, and one ⌘Z in the main window undoes all of it.
- [ ] Right-click a bookmark › New Rule for …: the editor opens filled in.

**Rediscover**
- [ ] The sidebar item lists up to 7 old, never-opened links. Open, Read, Not Now and Don't Suggest each remove one. Pick Others changes the list.
- [ ] Turn on the weekly notification: macOS asks for permission. (The notification itself comes with the first launch in a new week.)

**Listen**
- [ ] Select an article, ⌥⌘L: it is read aloud. Pause, continue (same word), skip, drag the slider, change speed and voice while it plays.
- [ ] Close the reader: it keeps reading, with controls at the bottom of the sidebar. An article in another language gets a matching voice.

**Tab sessions**
- [ ] ⇧⌘S with several tabs open in Safari, then in Chrome: tabs and windows are listed correctly. A Chrome incognito window is left out.
- [ ] Save, then **Done**: all tabs are still open. Reopen the session from the sidebar.
- [ ] Save again, then **Close These Tabs…** › Close Tabs: only the saved tabs close. A tab you moved to another page in between stays open.
- [ ] Try Arc if you use it: its pinned and space tabs are included, so look at the list before closing anything.
- [ ] Add as Bookmarks, Rename and Delete.

**Highlights import** (Settings › Import & Export)
- [ ] Kindle `My Clippings.txt`: books appear in the collection "Books", with notes and page numbers under Highlights. Import again: nothing is added.
- [ ] Readwise CSV: same, and books with an Amazon ID link to Amazon.
- [ ] Export JSON, delete a highlight, import the JSON: the highlight is back.

**Page changes**
- [ ] Right-click a news front page › Watch for Changes. Page Changes appears in the sidebar with "No changes so far" after the first check.
- [ ] Next day (or Check Now after 5 minutes): a notification, a blue dot, and What Changed with green and red lines. Clicking the notification opens the list.
- [ ] Watch a page that needs a login: it reports a problem instead of changes.

**PDFs**
- [ ] Drop a PDF from Finder onto the window and onto a collection; also save a PDF link with ⌃⌥D (try an address without ".pdf", such as an arXiv PDF).
- [ ] The inspector shows "PDF · n pages". ⇧⌘R shows it. Select text, ⇧⌘H: highlighted; also across two pages. Reopen: still there. Click a highlight: its card is selected.
- [ ] A word that appears only inside the PDF is found by search. ⌥⌘L reads it aloud.
- [ ] Move the original file away and open the bookmark: Savelark's copy opens.

**Share menu and Shortcuts** (move Savelark to Applications and open it once first)
- [ ] Safari › Share: "Save to Savelark" is listed. If not, turn it on in System Settings › General › Login Items & Extensions › Sharing. Save with a tag, with Savelark running and with Savelark quit.
- [ ] Shortcuts › new shortcut › search "Savelark": Save Link, Find Bookmarks, Get Next Read Later Link, Show Collection. Run each one.

**Ask Your Library** (⇧⌘K)
- [ ] Ask "what did I save about …?" for a topic you have saved: on macOS 26 with Apple Intelligence you get a short answer with numbered sources that open; on other Macs the matching bookmarks.
- [ ] Ask about something you never saved: it says so.

**Links for Switchboard**
- [ ] Right-click a collection › Copy Link to Collection, and open it from Safari's address bar: the collection is shown, also when Savelark was quit.
- [ ] Add `/open` to the end: all its links open in the right browser. With more than 10 links, Savelark asks first.
- [ ] Dragging a collection onto another one still nests it.

## v1.4 test checklist: licence and updates

Test builds run without a licence. Settings › Licence › **Ask for a licence** makes them behave like a release, with Dodo's test mode (card 4242 4242 4242 4242).
- [ ] Without a licence: the orange line is above the library; ⌃⌥D, ⌘N, dropping a link, importing and saving a session open Settings › Licence. Reading, search, sync and export still work.
- [ ] Buy opens the checkout page with the right number of Macs and price. The key arrives by email. Paste it and press Activate: the line disappears.
- [ ] Deactivate This Mac, then activate again. The third Mac of a 2-Mac key is refused with an explanation.
- [ ] Without a licence, save from the browser extension: it says it is kept, and arrives after activating.
- [ ] Release only: Savelark › Check for Updates… says you're up to date.
- [ ] The bird in the menu bar is readable on light and dark wallpapers.

## v1.3 test checklist: browser extensions

**Install in Chrome** (Edge, Brave, Arc and Vivaldi work the same way)
1. Move Savelark to the Applications folder and open it from there.
2. Savelark › Settings › Capture › Browser extension › **Save Extension Folder…** Keep the folder; the browser uses it from there.
3. In Chrome, open `chrome://extensions`, turn on **Developer mode** (top right), click **Load unpacked** and choose the folder.
4. Back in Savelark, turn on **Connect Google Chrome**.
5. Pin Savelark in Chrome's extensions menu (puzzle piece).

**Turn on in Safari** (test builds are not signed by Apple, so this is needed once per Safari launch)
1. Open Savelark once. In Safari › Settings › Advanced, turn on "Show features for web developers".
2. Develop menu › **Developer Settings…** › **Allow unsigned extensions**.
3. Safari › Settings › Extensions › turn on **Savelark for Safari**.

**Try in Chrome and in Safari**
- [ ] Before connecting Chrome: the popup says Savelark isn't connected; saving keeps the link. After connecting, opening the popup delivers it.
- [ ] Click the button, or ⌥⇧D: title, collections and tags are there. Save with a collection, two tags and a note, and check it in Savelark.
- [ ] Open the popup on the same page again: "Already saved in …". Change the note and Update. Show in Savelark brings the bookmark up.
- [ ] Right-click a link › Save Link to Savelark: a green ✓ on the button, and the link is in Savelark.
- [ ] Select a sentence, right-click › Save Selection as Savelark Highlight. In Savelark's reader (⇧⌘R) the sentence is highlighted in place.
- [ ] Quit Savelark and save a page: Savelark starts in the background, without its window, and has the page.
- [ ] On `chrome://settings` the popup says that only web pages can be saved.
- [ ] Turn off Connect Google Chrome: the popup says it isn't connected again.
- [ ] If you use Arc, please report whether connecting works: Arc doesn't document the folder.

## Known gaps and risks

- **The browser permission prompt is required** for the save shortcut. If the user clicks "Don't Allow", re-enable it in System Settings › Privacy & Security › Automation. The panel links there.
- **Safari import needs Full Disk Access** because `~/Library/Safari` is protected. The fallbacks are choosing the file in the open panel, or File › Export › Bookmarks in Safari.
- **Firefox** has no AppleScript tab access, so it uses the bookmarklet or the clipboard.
- **Arc sidebar import is best effort.** Arc's `StorableSidebar.json` format is undocumented and may change.
- **Sync conflicts:**
  - Since v1.1 sync is last-writer-wins per field (v1: per bookmark). A v1 Mac in the same folder still merges whole bookmarks.
  - It depends on reasonably correct clocks.
  - iCloud may take a while to upload or download files; Savelark only sees them once they are on disk.
- **Ad-hoc signing:**
  - Launch at login through `SMAppService` should work, but it may need approval in Login Items, and it can break if the app is moved after enabling it.
  - Automation permissions are tied to the code signature, so each new nightly build may prompt again.
- **Hotkeys:**
  - ⌃⌥D and ⌃⌥B are global and may clash with other apps. Savelark warns about a clash it can detect.
  - The Quick Save and launcher panels are non-activating floating panels. Report any focus quirks.
- Grid view supports arrow keys and Return once it has keyboard focus (click a card first).
- Undo (v1.1) doesn't cover permanent deletion, highlight edits or imports.
- v1.1 risks (never run on a real Mac yet):
  - Page capture uses a hidden web view without a window; some JavaScript-heavy sites may render little or nothing, and sites behind logins archive their login page.
  - The reader's article detection is a heuristic; expect odd results on some layouts (report URLs).
  - Opening a `.webarchive` in `WKWebView` (Saved Page) is the riskiest call; report blank pages.
  - Chromium profile routing relies on `open -n -a … --args --profile-directory=…`.
  - Apple Intelligence output is parsed from plain text; odd answers are possible.
  - Spotlight indexing from an ad-hoc signed app has not been verified.
- v1.2 risks (checked by automated tests on a CI Mac, never used by hand yet):
  - The Share menu item and Shortcuts actions are built and registered, but ad-hoc signed; macOS may treat them more strictly than in a signed release.
  - Tab reading depends on each browser's AppleScript support. Safari can't say which windows are private.
  - Text comparison of watched pages is a heuristic; report pages that raise false alarms.
  - PDF text order comes from PDFKit; multi-column papers may read out of order.
  - Since v1.2, Savelark may load plain `http://` pages (App Transport Security is off), because bookmarks can point to them.
- v1.3 risks: the Chrome extension was tested in Chromium on Linux, not yet in Chrome on a Mac; the Safari extension is packaged and registered by macOS, but has never been opened in Safari.
- Not included: Firefox extension (use the bookmarklet), iPhone app, text recognition in scanned PDFs.

See SPEC.md §8.7 for what comes later.
