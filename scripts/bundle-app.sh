#!/usr/bin/env bash
# Wraps a SwiftPM executable into a runnable, ad-hoc signed .app.
# Usage: scripts/bundle-app.sh <AppDir>   (run from repo root, after swift build -c release)
# Expects apps/<AppDir>/Support/Info.plist; optional Support/AppIcon.icns,
# Support/<AppDir>.entitlements, and SwiftPM resource bundles.
# SIGN_IDENTITY="Developer ID Application" signs for release instead: hardened runtime and
# Apple's timestamp, which notarization requires.
# Optional hooks, called with the .app path: Support/bundle-extras.sh (before signing; may add and sign
# app extensions in Contents/PlugIns) and Support/verify-bundle.sh (after signing, only when CI is set).
set -euo pipefail

APP="$1"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$ROOT/apps/$APP"
cd "$SRC"

BIN_DIR="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)"
EXEC="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' Support/Info.plist)"
OUT="$ROOT/dist/$APP.app"

rm -rf "$OUT"
mkdir -p "$OUT/Contents/MacOS" "$OUT/Contents/Resources"
cp "$BIN_DIR/$EXEC" "$OUT/Contents/MacOS/$EXEC"
cp Support/Info.plist "$OUT/Contents/Info.plist"
[ -f Support/AppIcon.icns ] && cp Support/AppIcon.icns "$OUT/Contents/Resources/"
for b in "$BIN_DIR"/*.bundle; do [ -e "$b" ] && cp -R "$b" "$OUT/Contents/Resources/"; done

[ -f Support/bundle-extras.sh ] && BIN_DIR="$BIN_DIR" bash Support/bundle-extras.sh "$OUT"

ENT=()
[ -f "Support/$APP.entitlements" ] && ENT=(--entitlements "Support/$APP.entitlements")
if [ -n "${SIGN_IDENTITY:-}" ]; then
  # Never --deep: extensions and helpers were already signed by bundle-extras.sh with their own entitlements.
  codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" ${ENT[@]+"${ENT[@]}"} "$OUT"
else
  # --deep would re-sign extensions with the app's entitlements, so bundles that contain any are signed without it.
  DEEP=(--deep)
  [ -d "$OUT/Contents/PlugIns" ] && DEEP=()
  codesign --force ${DEEP[@]+"${DEEP[@]}"} --sign - ${ENT[@]+"${ENT[@]}"} "$OUT"
fi
codesign --verify --deep --strict --verbose=2 "$OUT"
[ -n "${CI:-}" ] && [ -f Support/verify-bundle.sh ] && bash Support/verify-bundle.sh "$OUT"

cd "$ROOT/dist"
rm -f "$APP.zip"
ditto -c -k --keepParent "$APP.app" "$APP.zip"
echo "Bundled $OUT"
