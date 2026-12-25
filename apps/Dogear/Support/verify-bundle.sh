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
rm -rf "$APPDIR/Dogear.app"; cp -R "$OUT" "$APPDIR/Dogear.app"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$APPDIR/Dogear.app"
pluginkit -a "$APPDIR/Dogear.app/Contents/PlugIns/DogearShare.appex" || true
sleep 3
echo "Share extension as macOS sees it:"
pluginkit -m -v -i com.inertiaprojects.dogear.share | tee /tmp/pk.txt
grep -q com.inertiaprojects.dogear.share /tmp/pk.txt || { echo "error: macOS did not register the share extension"; exit 1; }

open "$APPDIR/Dogear.app"
sleep 12
pgrep -x Dogear >/dev/null || { echo "error: Dogear did not stay open"; cat ~/Library/Logs/DiagnosticReports/Dogear* 2>/dev/null | head -60; exit 1; }
echo "launch check ok"
pkill -x Dogear || true
