#!/usr/bin/env bash
# Called by scripts/bundle-app.sh before the app is signed. Adds what plain SwiftPM can't produce:
#  1. Contents/PlugIns/DogearShare.appex, the Share menu extension (own sandbox entitlement, signed here).
#     DogearSafari.appex, the Safari extension, and Contents/Helpers/DogearBridge, the helper for Chrome and its relatives.
#  2. Contents/Resources/Metadata.appintents, which Shortcuts reads to find the app's actions.
# Usage: bundle-extras.sh <path to Savelark.app>. Honours SIGN_IDENTITY like bundle-app.sh does.
set -euo pipefail
OUT="$1"
HERE="$(cd "$(dirname "$0")/.." && pwd)"
SDK="$(xcrun --sdk macosx --show-sdk-path)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
plist() { /usr/libexec/PlistBuddy -c "$1" "$2"; }

RUNTIME=()
[ -n "${SIGN_IDENTITY:-}" ] && RUNTIME=(--options runtime --timestamp)
sign() { codesign --force ${RUNTIME[@]+"${RUNTIME[@]}"} --sign "${SIGN_IDENTITY:--}" "$@"; }

# universal <output> <module> <swiftc arguments…>: compiles for both processor types.
universal() {
  local out="$1" module="$2"; shift 2
  for arch in arm64 x86_64; do
    xcrun swiftc -swift-version 5 -O -module-name "$module" -target "$arch-apple-macos14.0" -sdk "$SDK" "$@" -o "$WORK/$module-$arch"
  done
  mkdir -p "$(dirname "$out")"
  lipo -create "$WORK/$module-arm64" "$WORK/$module-x86_64" -output "$out"
}

# appex <name> <source folder> <more sources…>: an app extension with the app's version number. Signed by the caller.
appex() {
  local name="$1" src="$2" a="$OUT/Contents/PlugIns/$1.appex"; shift 2
  universal "$a/Contents/MacOS/$name" "$name" -parse-as-library -application-extension "$src"/*.swift "$@" -Xlinker -e -Xlinker _NSExtensionMain
  cp "$src/Info.plist" "$a/Contents/Info.plist"
  for k in CFBundleShortVersionString CFBundleVersion; do plist "Set :$k $(plist "Print :$k" "$OUT/Contents/Info.plist")" "$a/Contents/Info.plist"; done
}

# --- 1. Extensions and the browser helper
MAILBOX="$HERE/Sources/Dogear/Logic/BridgeMailbox.swift"
appex DogearShare "$HERE/ShareExtension"
sign --entitlements "$HERE/ShareExtension/DogearShare.entitlements" "$OUT/Contents/PlugIns/DogearShare.appex"

appex DogearSafari "$HERE/SafariExtension" "$MAILBOX"
"$HERE/Extension/build.sh" safari "$OUT/Contents/PlugIns/DogearSafari.appex/Contents/Resources"
sign --entitlements "$HERE/SafariExtension/DogearSafari.entitlements" "$OUT/Contents/PlugIns/DogearSafari.appex"

universal "$OUT/Contents/Helpers/DogearBridge" DogearBridge "$HERE/BrowserHelper/main.swift" "$MAILBOX"
sign --identifier com.inertiaprojects.dogear.bridge "$OUT/Contents/Helpers/DogearBridge"
cp "$HERE/Support/MenuBarIcon.png" "$HERE/Support/MenuBarIcon@2x.png" "$OUT/Contents/Resources/"
# SwiftPM's checkouts are read-only, which would stop macOS from clearing the download mark.
install -m 644 "$HERE/.build/checkouts/Sparkle/LICENSE" "$OUT/Contents/Resources/Sparkle-LICENSE.txt"
"$HERE/Extension/build.sh" unpacked "$OUT/Contents/Resources/BrowserExtension"

# --- 2. Shortcuts metadata: the step Xcode runs after compiling. The compiler side is a list of constant
#        values per source file, limited to the App Intents protocols.
cat > "$WORK/protocols.json" <<'J'
["AnyResolverProviding","AppEntity","AppEnum","AppExtension","AppIntent","AppIntentsPackage","AppShortcutProviding","AppShortcutsProvider","DynamicOptionsProvider","EntityPropertyQuery","EntityQuery","EntityStringQuery","TransientAppEntity","URLRepresentableEntity","URLRepresentableEnum","URLRepresentableIntent","_IntentValueRepresentable"]
J
FRAMEWORKS="$(dirname "$(find "$HERE/.build/artifacts" -path '*macos*' -name Sparkle.framework -type d -prune | head -1)")"
find "$HERE/Sources/Dogear" -name '*.swift' | sort > "$WORK/sources.txt"
xcrun swiftc -swift-version 5 -O -wmo -parse-as-library -module-name Dogear -target arm64-apple-macos14.0 -sdk "$SDK" \
  -F "$FRAMEWORKS" @"$WORK/sources.txt" -c -o "$WORK/Dogear.o" -suppress-warnings \
  -emit-const-values-path "$WORK/Dogear.swiftconstvalues" \
  -Xfrontend -const-gather-protocols-file -Xfrontend "$WORK/protocols.json"
ls -la "$WORK"
echo "$WORK/Dogear.swiftconstvalues" > "$WORK/constvalues.txt"
XCODE_BUILD="$(xcodebuild -version | awk '/Build version/ {print $3}')"
TOOLCHAIN="$(dirname "$(dirname "$(dirname "$(xcrun -f swiftc)")")")"
if ! xcrun appintentsmetadataprocessor --output "$OUT/Contents/Resources" --toolchain-dir "$TOOLCHAIN" \
  --module-name Dogear --sdk-root "$SDK" --xcode-version "$XCODE_BUILD" --platform-family macOS \
  --deployment-target 14.0 --bundle-identifier com.inertiaprojects.dogear --target-triple arm64-apple-macos14.0 \
  --binary-file "$OUT/Contents/MacOS/Savelark" --source-file-list "$WORK/sources.txt" \
  --swift-const-vals-list "$WORK/constvalues.txt" --force --compile-time-extraction --deployment-aware-processing \
  --no-app-shortcuts-localization; then
  xcrun appintentsmetadataprocessor --help || true
  exit 1
fi
