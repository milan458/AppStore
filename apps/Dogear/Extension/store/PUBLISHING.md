# Publishing the extension

Nothing here has been submitted anywhere. These are the steps for the owner of the store accounts.

## Files
- `savelark-chrome-1.4.0.zip`: upload this. Rebuild with `Extension/build.sh store Extension/store/savelark-chrome-<version>.zip` after changing anything in `src/`.
- `LISTING.md`: name, descriptions and the answers for the permission and data questions.
- `PRIVACY.md`: draft privacy policy. The store needs it at a public web address; add a contact address first.
- Icon: `src/icons/128.png`. Screenshots (1280×800) still have to be taken on a real Mac.

## The extension ID
Savelark's helper answers only extensions whose ID is in `Bridge.extensionIDs` (`Sources/Dogear/Logic/BridgeMailbox.swift`).

- **Local testing:** `src/manifest.json` contains a public `key`. It gives the unpacked extension the same ID on every computer:
  `mjjnjfepnjcpimjghjjkllceooneaobk`. The matching private key was deleted; it isn't needed for this.
- **Store:** each store assigns its own ID on the first upload. The store zip has no `key`.

So, once per store:
1. Create the item and upload the zip as a **draft**. Don't publish yet.
2. Copy the item ID from the dashboard and add it to `Bridge.extensionIDs`, next to the existing one. Remove the "Coming soon" branch in `BrowserExtensionSettings.swift`.
3. Release a Savelark version that contains it. Connected browsers pick up the new ID at Savelark's next launch.
4. Only then publish the extension. The other way round, it couldn't reach any installed Savelark.

Optional: the Chrome dashboard shows the item's public key (Package tab). Put it into `key` in `src/manifest.json` and the unpacked
extension gets the store's ID too; the old ID can then be removed from the list.

## Which stores
- Chrome Web Store: needs a developer account (one-time fee). Also serves Brave, Arc and Vivaldi, and Edge when the user allows other stores.
- Edge Add-ons (optional): separate account and item, same zip, its own ID.
- Safari: no store upload. The extension is inside Savelark.app. For other people's Macs, Savelark must be signed with the Developer ID
  certificate and notarized; that works from Safari 18.4. The App Store is not an option with the current design, because the extension's
  file access exception is not normally accepted there.
