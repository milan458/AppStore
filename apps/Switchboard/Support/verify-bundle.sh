#!/usr/bin/env bash
# Called by scripts/bundle-app.sh on CI after signing: starts the bundled app and checks it from outside.
set -euo pipefail
python3 "$(dirname "$0")/../Tests/smoke.py"
