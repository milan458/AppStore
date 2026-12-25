#!/usr/bin/env bash
# Called by scripts/bundle-app.sh before the app is signed. Adds what plain SwiftPM can't produce:
#  1. Contents/PlugIns/DogearShare.appex, the Share menu extension (own sandbox entitlement, signed here).
#  2. Contents/Resources/Metadata.appintents, which Shortcuts reads to find Dogear's actions.
# Usage: bundle-extras.sh <path to Dogear.app>. Honours SIGN_IDENTITY like bundle-app.sh does.
set -euo pipefail
OUT="$1"
HERE="$(cd "$(dirname "$0")/.." && pwd)"
SDK="$(xcrun --sdk macosx --show-sdk-path)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
plist() { /usr/libexec/PlistBuddy -c "$1" "$2"; }

# --- 1. Share extension
APPEX="$OUT/Contents/PlugIns/DogearShare.appex"
mkdir -p "$APPEX/Contents/MacOS"
for arch in arm64 x86_64; do
  xcrun swiftc -swift-version 5 -O -parse-as-library -application-extension -module-name DogearShare \
    -target "$arch-apple-macos14.0" -sdk "$SDK" "$HERE"/ShareExtension/*.swift \
    -Xlinker -e -Xlinker _NSExtensionMain -o "$WORK/DogearShare-$arch"
done
lipo -create "$WORK/DogearShare-arm64" "$WORK/DogearShare-x86_64" -output "$APPEX/Contents/MacOS/DogearShare"
cp "$HERE/ShareExtension/Info.plist" "$APPEX/Contents/Info.plist"
plist "Set :CFBundleShortVersionString $(plist 'Print :CFBundleShortVersionString' "$OUT/Contents/Info.plist")" "$APPEX/Contents/Info.plist"
plist "Set :CFBundleVersion $(plist 'Print :CFBundleVersion' "$OUT/Contents/Info.plist")" "$APPEX/Contents/Info.plist"
RUNTIME=()
[ -n "${SIGN_IDENTITY:-}" ] && RUNTIME=(--options runtime --timestamp)
codesign --force ${RUNTIME[@]+"${RUNTIME[@]}"} --sign "${SIGN_IDENTITY:--}" \
  --entitlements "$HERE/ShareExtension/DogearShare.entitlements" "$APPEX"

# --- 2. Shortcuts metadata: the step Xcode runs after compiling. The compiler side is a list of constant
#        values per source file, limited to the App Intents protocols.
cat > "$WORK/protocols.json" <<'J'
["AnyResolverProviding","AppEntity","AppEnum","AppExtension","AppIntent","AppIntentsPackage","AppShortcutProviding","AppShortcutsProvider","DynamicOptionsProvider","EntityPropertyQuery","EntityQuery","EntityStringQuery","TransientAppEntity","URLRepresentableEntity","URLRepresentableEnum","URLRepresentableIntent","_IntentValueRepresentable"]
J
find "$HERE/Sources/Dogear" -name '*.swift' | sort > "$WORK/sources.txt"
xcrun swiftc -swift-version 5 -O -wmo -parse-as-library -module-name Dogear -target arm64-apple-macos14.0 -sdk "$SDK" \
  @"$WORK/sources.txt" -c -o "$WORK/Dogear.o" -suppress-warnings \
  -emit-const-values-path "$WORK/Dogear.swiftconstvalues" \
  -Xfrontend -const-gather-protocols-file -Xfrontend "$WORK/protocols.json"
ls -la "$WORK"
echo "$WORK/Dogear.swiftconstvalues" > "$WORK/constvalues.txt"
XCODE_BUILD="$(xcodebuild -version | awk '/Build version/ {print $3}')"
TOOLCHAIN="$(dirname "$(dirname "$(dirname "$(xcrun -f swiftc)")")")"
if ! xcrun appintentsmetadataprocessor --output "$OUT/Contents/Resources" --toolchain-dir "$TOOLCHAIN" \
  --module-name Dogear --sdk-root "$SDK" --xcode-version "$XCODE_BUILD" --platform-family macOS \
  --deployment-target 14.0 --bundle-identifier com.inertiaprojects.dogear --target-triple arm64-apple-macos14.0 \
  --binary-file "$OUT/Contents/MacOS/Dogear" --source-file-list "$WORK/sources.txt" \
  --swift-const-vals-list "$WORK/constvalues.txt" --force --compile-time-extraction --deployment-aware-processing \
  --no-app-shortcuts-localization; then
  xcrun appintentsmetadataprocessor --help || true
  exit 1
fi
