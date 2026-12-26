#!/usr/bin/env bash
# Wraps a SwiftPM executable into a runnable, ad-hoc signed .app.
# Usage: scripts/bundle-app.sh <AppDir>   (run from repo root, after swift build -c release)
# Expects apps/<AppDir>/Support/Info.plist; optional Support/AppIcon.icns,
# Support/<AppDir>.entitlements, and SwiftPM resource bundles.
# Optional hooks, called with the .app path: Support/bundle-extras.sh (before signing; may add and sign
# app extensions in Contents/PlugIns) and Support/verify-bundle.sh (after an ad-hoc signing, only when CI is set).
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

# Frameworks (Sparkle), from the build folder or the package's own download.
FRAMEWORK="$(find "$BIN_DIR" .build/artifacts -name Sparkle.framework -type d -prune 2>/dev/null | head -1)"
if grep -q sparkle-project Package.swift; then
  [ -n "$FRAMEWORK" ] || { echo "error: Sparkle.framework was not found"; exit 1; }
  mkdir -p "$OUT/Contents/Frameworks"
  ditto "$FRAMEWORK" "$OUT/Contents/Frameworks/Sparkle.framework"
fi

[ -f Support/bundle-extras.sh ] && BIN_DIR="$BIN_DIR" bash Support/bundle-extras.sh "$OUT"

ENT=()
[ -f "Support/$APP.entitlements" ] && ENT=(--entitlements "Support/$APP.entitlements")
if [ -n "${SIGN_IDENTITY:-}" ] || [ -d "$OUT/Contents/PlugIns" ]; then
  # Inside out: Sparkle's helpers, the framework, then the app. Bundles with extensions are never signed
  # with --deep, which would give the extensions the app's entitlements; bundle-extras.sh has signed those.
  RUNTIME=()
  [ -n "${SIGN_IDENTITY:-}" ] && RUNTIME=(--options runtime --timestamp)
  sign() { codesign --force ${RUNTIME[@]+"${RUNTIME[@]}"} --sign "${SIGN_IDENTITY:--}" "$@"; }
  S="$OUT/Contents/Frameworks/Sparkle.framework"
  if [ -d "$S" ]; then
    for part in "$S"/Versions/B/XPCServices/*.xpc "$S/Versions/B/Autoupdate" "$S/Versions/B/Updater.app" "$S"; do
      [ -e "$part" ] || continue
      sign --preserve-metadata=entitlements "$part"
    done
  fi
  sign ${ENT[@]+"${ENT[@]}"} "$OUT"
else
  codesign --force --deep --sign - ${ENT[@]+"${ENT[@]}"} "$OUT"
fi
codesign --verify --deep --strict --verbose=2 "$OUT"
if [ -n "${SIGN_IDENTITY:-}" ]; then
  # macOS stops an app at launch when a framework inside it is signed by another team.
  team() { codesign -dv "$1" 2>&1 | sed -n 's/^TeamIdentifier=//p'; }
  want="$(team "$OUT")"
  while IFS= read -r part; do
    [ "$(team "$part")" = "$want" ] || { echo "error: $part is signed by another team"; exit 1; }
  done < <(find "$OUT/Contents" \( -name "*.framework" -o -name "*.xpc" -o -name "*.app" -o -name "*.appex" -o -name Autoupdate -o -path "*/Contents/Helpers/*" \) -not -type l)
fi

if [ -n "${CI:-}" ] && [ -z "${SIGN_IDENTITY:-}" ] && [ -f Support/verify-bundle.sh ]; then bash Support/verify-bundle.sh "$OUT"; fi

cd "$ROOT/dist"
rm -f "$NAME.zip"
ditto -c -k --keepParent "$NAME.app" "$NAME.zip"
echo "Bundled $OUT"
