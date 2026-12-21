# Dogear

A native macOS bookmark manager by Inertia Projects. It saves the current browser tab with one shortcut, finds anything with fuzzy search, organises links into nested collections and tags, and syncs through iCloud Drive or any other synced folder. Product decisions and sources are in [SPEC.md](SPEC.md).

- Bundle ID: `com.inertiaprojects.dogear`. Requires macOS 14 or later. Distributed as a direct download, not sandboxed.
- Build: GitHub Actions (`app/Dogear` branch). The zip is attached to the `nightly-Dogear` prerelease.
- Data:
  - Library: `~/Library/Application Support/com.inertiaprojects.dogear/library.json`
  - Image cache: `~/Library/Caches/com.inertiaprojects.dogear/images/`
  - Sync files (when sync is on): `library-<device>.json` in the chosen folder. The default folder is `iCloud Drive/Dogear/`.

## First run

1. Download `Dogear.zip` from the `nightly-Dogear` release and unzip it. The build is ad-hoc signed, so right-click the app › **Open** the first time. If macOS still refuses, run `xattr -dr com.apple.quarantine Dogear.app`.
2. Onboarding has five steps: welcome, shortcuts and a browser test, sync, import, and launch at login.

## Test checklist

**Capture**
- [ ] In Safari, open a page and press **⌃⌥D**. macOS asks once to allow Dogear to control Safari: allow it. The Quick Save panel should show the page title and a preview, and Return saves it. A "Saved to Dogear" toast appears.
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
  - ⌘↩ shows it in Dogear.
  - ⌘1–9 opens the nth result.
  - ⌘C copies the link and ⇧⌘C copies it as Markdown.
  - Esc clears the query, then closes the launcher.
- [ ] View modes: Grid, List and Compact (⌘1/⌘2/⌘3). Sort menu.

**Import / export** (Settings › Import & Export, or onboarding)
- [ ] **From Safari**:
  - Without Full Disk Access you should see the explanation and buttons.
  - Grant access, relaunch and import. Reading List items should arrive marked Read Later.
- [ ] From Chrome, Brave, Edge and Arc. Folders should become collections. With several profiles, each profile becomes a sub-collection.
- [ ] From a file: Safari's or Chrome's exported HTML, Pinboard JSON, Raindrop CSV, Dogear JSON. Re-importing the same file should skip duplicates.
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

## Known gaps and risks

- **The browser permission prompt is required** for the save shortcut. If the user clicks "Don't Allow", re-enable it in System Settings › Privacy & Security › Automation. The panel links there.
- **Safari import needs Full Disk Access** because `~/Library/Safari` is protected. The fallbacks are choosing the file in the open panel, or File › Export › Bookmarks in Safari.
- **Firefox** has no AppleScript tab access, so it uses the bookmarklet or the clipboard.
- **Arc sidebar import is best effort.** Arc's `StorableSidebar.json` format is undocumented and may change.
- **Sync conflicts:**
  - Sync is last-writer-wins per bookmark, not per field.
  - It depends on reasonably correct clocks.
  - iCloud may take a while to upload or download files; Dogear only sees them once they are on disk.
- **Ad-hoc signing:**
  - Launch at login through `SMAppService` should work, but it may need approval in Login Items, and it can break if the app is moved after enabling it.
  - Automation permissions are tied to the code signature, so each new nightly build may prompt again.
- **Hotkeys:**
  - ⌃⌥D and ⌃⌥B are global and may clash with other apps. Dogear warns about a clash it can detect.
  - The Quick Save and launcher panels are non-activating floating panels. Report any focus quirks.
- Grid view supports arrow keys and Return once it has keyboard focus (click a card first); ⇧-click and ⌘-click multi-select there, but ⇧-arrow range selection is not implemented.
- There is no undo yet; Trash is the safety net.
- Not in v1:
  - Reader view, page archives and highlights.
  - Browser extensions and the Share extension.
  - iOS app.
  - AI tagging.
  - Spotlight and Shortcuts integration.

See SPEC.md §5 for the roadmap.
