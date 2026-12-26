# Store listing (draft)

**Name:** Savelark

**Summary (max. 132 characters):** Save pages, links and highlights to the Savelark bookmark manager on your Mac.

**Category:** Productivity / Workflow & Planning. **Language:** English.

**Description:**

> Save what you find to Savelark, the bookmark manager on your Mac.
>
> • Click the button or press Option-Shift-D to save the page: choose a collection, add tags and a note, or mark it Read Later.
> • See at once if a page is already saved, change it, or show it in Savelark.
> • Right-click a link to save it without opening it.
> • Select text and save it as a highlight on that page's bookmark.
>
> Everything goes straight to the Savelark app on the same Mac. The extension has no account, no server and no tracking, and it can't read
> the pages you visit: it only looks at a page when you use it there.
>
> Requires the Savelark app for Mac (macOS 14 or later). Connect your browser in Savelark under Settings › Capture › Browser extension.

**Single purpose:** Saving web pages, links and selected text to the Savelark app on the user's own Mac.

## Permission justifications

| Permission | Why |
|---|---|
| `nativeMessaging` | The only way to hand a saved page to the Savelark app on the same Mac. The extension makes no network requests. |
| `activeTab` | To know the address and title of the page being saved, only after the user clicks the button, uses the shortcut or picks a menu command. Used instead of access to all sites. |
| `scripting` | Runs once, after "Save Selection as Savelark Highlight" is chosen, to read the selected text and up to 40 characters before and after it, so that Savelark can find the passage again. |
| `contextMenus` | Adds "Save Link to Savelark" and "Save Selection as Savelark Highlight". |
| `storage` | Keeps saves in the browser while Savelark can't be reached, so that none is lost. They are removed once Savelark has them. |

**Host permissions:** none. **Remote code:** none; all code is in the package.

## Data use answers
- Collected (handled) data: "Website content" and "Web history" in the store's terms, because the address, title and selected text of a page the user saves are passed to the user's own app. Nothing is sent to the developer or anyone else.
- Not sold, not used for anything but the single purpose, not used for creditworthiness.

## Notes for the reviewer
The extension needs the Savelark Mac app. Without it, the popup says that Savelark isn't connected and keeps saves locally. Add a download link to a
notarized Savelark build here.
