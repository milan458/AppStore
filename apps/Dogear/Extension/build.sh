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
    # Safari doesn't support modules in background scripts: join the three files into a plain one.
    import os, re
    d = os.path.dirname(p)
    code = "".join(open(os.path.join(d, f)).read() for f in ("bridge.js", "selection.js", "background.js"))
    code = re.sub(r"^import .*?;\n", "", code, flags=re.M)
    code = re.sub(r"^export ", "", code, flags=re.M)
    assert "import " not in code and "\nexport" not in code
    open(os.path.join(d, "background.js"), "w").write("(() => {\n" + code + "})();\n")
    m["background"] = {"scripts": ["background.js"], "persistent": False}
json.dump(m, open(p, "w"), indent=2)
P
    if [ "$KIND" = store ]; then
      mkdir -p "$(dirname "$OUT")"; OUT="$(cd "$(dirname "$OUT")" && pwd)/$(basename "$OUT")"; rm -f "$OUT"
      (cd "$D" && find . -type f -exec touch -t 202601010000 {} + && find . -type f | sed 's#^\./##' | sort | zip -qX "$OUT" -@); rm -rf "$D"
    fi ;;
  *) echo "unknown kind $KIND"; exit 1 ;;
esac
