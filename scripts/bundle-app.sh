#!/usr/bin/env bash
# Wraps a SwiftPM executable into a runnable, ad-hoc signed .app.
# Usage: scripts/bundle-app.sh <AppDir>   (run from repo root, after swift build -c release)
# Expects apps/<AppDir>/Support/Info.plist; optional Support/AppIcon.icns,
# Support/<AppDir>.entitlements, and SwiftPM resource bundles.
# SIGN_IDENTITY="Developer ID Application" signs for release instead: hardened runtime and
# Apple's timestamp, which notarization requires.
set -euo pipefail

APP="$1"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$ROOT/apps/$APP"
cd "$SRC"

BIN_DIR="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)"
EXEC="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' Support/Info.plist)"
# The name people see; the folder can keep an older one (apps/Harbor is LagoonDock).
NAME="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleName' Support/Info.plist)"
OUT="$ROOT/dist/$NAME.app"

rm -rf "$OUT"
mkdir -p "$OUT/Contents/MacOS" "$OUT/Contents/Resources"
cp "$BIN_DIR/$EXEC" "$OUT/Contents/MacOS/$EXEC"
cp Support/Info.plist "$OUT/Contents/Info.plist"
[ -f Support/AppIcon.icns ] && cp Support/AppIcon.icns "$OUT/Contents/Resources/"
for b in "$BIN_DIR"/*.bundle; do [ -e "$b" ] && cp -R "$b" "$OUT/Contents/Resources/"; done

ENT=()
[ -f "Support/$APP.entitlements" ] && ENT=(--entitlements "Support/$APP.entitlements")
if [ -n "${SIGN_IDENTITY:-}" ]; then
  codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" ${ENT[@]+"${ENT[@]}"} "$OUT"
else
  codesign --force --deep --sign - ${ENT[@]+"${ENT[@]}"} "$OUT"
fi
codesign --verify --deep --strict --verbose=2 "$OUT"

cd "$ROOT/dist"
rm -f "$NAME.zip"
ditto -c -k --keepParent "$NAME.app" "$NAME.zip"
echo "Bundled $OUT"
