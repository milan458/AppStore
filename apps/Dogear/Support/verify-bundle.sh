#!/usr/bin/env bash
# Runs on the CI Mac after signing: proves that macOS accepts the extension and the Shortcuts metadata, and that
# the app starts and stays up. Uses the runner's throwaway home folder, so it only runs when CI is set.
set -euo pipefail
OUT="$1"
APPEX="$OUT/Contents/PlugIns/DogearShare.appex"
codesign --verify --strict --verbose=2 "$APPEX"
codesign -d --entitlements - "$APPEX" 2>/dev/null | grep -q app-sandbox || { echo "error: the share extension lost its sandbox entitlement"; exit 1; }
lipo -archs "$APPEX/Contents/MacOS/DogearShare"

META="$OUT/Contents/Resources/Metadata.appintents/extract.actionsdata"
[ -f "$META" ] || { echo "error: no Shortcuts metadata"; find "$OUT/Contents/Resources" | head -20; exit 1; }
echo "Shortcuts actions in the bundle:"
python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); print(sorted(d["actions"])); print("entities", sorted(d.get("entities",{}))); assert d["actions"]' "$META"

APPDIR="$HOME/Applications"; mkdir -p "$APPDIR"
rm -rf "$APPDIR/Savelark.app"; cp -R "$OUT" "$APPDIR/Savelark.app"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$APPDIR/Savelark.app"
pluginkit -a "$APPDIR/Savelark.app/Contents/PlugIns/DogearShare.appex" || true
sleep 3
echo "Share extension as macOS sees it:"
pluginkit -m -v -i com.inertiaprojects.dogear.share | tee /tmp/pk.txt
grep -q com.inertiaprojects.dogear.share /tmp/pk.txt || { echo "error: macOS did not register the share extension"; exit 1; }

pluginkit -a "$APPDIR/Savelark.app/Contents/PlugIns/DogearSafari.appex" || true
sleep 2
echo "Safari extension as macOS sees it:"
pluginkit -m -v -p com.apple.Safari.web-extension | tee /tmp/pk.txt
grep -q com.inertiaprojects.dogear.safari /tmp/pk.txt || { echo "error: macOS did not register the Safari extension"; exit 1; }

# Apple's own checker for web extensions, only for its opinion on the manifest.
CONV="$(mktemp -d)"
xcrun safari-web-extension-converter "$OUT/Contents/PlugIns/DogearSafari.appex/Contents/Resources" --project-location "$CONV" --app-name Check \
  --bundle-identifier com.inertiaprojects.check --macos-only --copy-resources --no-open --no-prompt 2>&1 | head -30 || echo "(converter not available)"

open "$APPDIR/Savelark.app"
sleep 12
pgrep -x Savelark >/dev/null || { echo "error: Savelark did not stay open"; cat ~/Library/Logs/DiagnosticReports/Savelark* 2>/dev/null | head -60; exit 1; }
echo "launch check ok"

# The browser helper with the real app, then with the app closed: the helper has to start it.
HERE="$(cd "$(dirname "$0")/.." && pwd)"
python3 "$HERE/Support/verify-bridge.py" "$APPDIR/Savelark.app"

# Safari's handler can't be run without Safari. A small app with exactly its entitlements and mailbox code can: it shows
# whether the sandbox lets it reach Savelark, and that it can't read the library itself.
P="$(mktemp -d)/Probe.app"; mkdir -p "$P/Contents/MacOS"
cp "$HERE/Support/probe.plist" "$P/Contents/Info.plist"
mkdir -p "$P/src" && cp "$HERE/Support/probe.swift" "$P/src/main.swift"
xcrun swiftc -swift-version 5 "$P/src/main.swift" "$HERE/Sources/Dogear/Logic/BridgeMailbox.swift" -o "$P/Contents/MacOS/Probe"
rm -r "$P/src"
codesign --force --sign - --entitlements "$HERE/SafariExtension/DogearSafari.entitlements" "$P"
"$P/Contents/MacOS/Probe" || { echo "error: a sandboxed process can't reach Savelark's mailbox"; exit 1; }
pkill -x Savelark || true
