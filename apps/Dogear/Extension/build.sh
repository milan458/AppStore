#!/usr/bin/env bash
# Builds the variants of the extension. Usage: build.sh unpacked|store|safari <output folder or .zip>
#   unpacked: as in src/, with "key", so the ID is always the one Dogear's helper accepts
#   store:    a zip without "key" (the store assigns its own ID, see store/PUBLISHING.md)
#   safari:   for the Safari extension bundle; Safari doesn't know "key" or minimum_chrome_version
set -euo pipefail
KIND="$1"; OUT="$2"; HERE="$(cd "$(dirname "$0")" && pwd)"
case "$KIND" in
  unpacked) mkdir -p "$OUT"; cp -R "$HERE/src/." "$OUT/" ;;
  store|safari)
    D="$OUT"; [ "$KIND" = store ] && D="$(mktemp -d)"
    mkdir -p "$D"; cp -R "$HERE/src/." "$D/"
    python3 - "$D/manifest.json" "$KIND" <<'P'
import json, sys
p, kind = sys.argv[1:]
m = json.load(open(p))
del m["key"]
if kind == "safari":
    del m["minimum_chrome_version"]
json.dump(m, open(p, "w"), indent=2)
P
    if [ "$KIND" = store ]; then
      mkdir -p "$(dirname "$OUT")"; OUT="$(cd "$(dirname "$OUT")" && pwd)/$(basename "$OUT")"; rm -f "$OUT"
      (cd "$D" && find . -type f -exec touch -t 202601010000 {} + && find . -type f | sed 's#^\./##' | sort | zip -qX "$OUT" -@); rm -rf "$D"
    fi ;;
  *) echo "unknown kind $KIND"; exit 1 ;;
esac
