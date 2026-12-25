#!/usr/bin/env bash
# Run by CI after the app is bundled: unit tests and a smoke test of the bundled app, side by side.
# The smoke test replaces Switchboard's configuration, so it only runs on CI.
set -uo pipefail
cd "$(dirname "$0")"
LOG="$(mktemp)"
python3 Tests/smoke.py > "$LOG" 2>&1 & SMOKE=$!
swift test --scratch-path .build-tests 2>&1 | grep -vE "^\[[0-9]+/[0-9]+\]|Test (Case|Suite) .* (started|passed)" | tail -70
UNIT="${PIPESTATUS[0]}"
wait "$SMOKE"; RESULT=$?
echo "--- smoke test"
tail -60 "$LOG"
[ "$UNIT" = 0 ] && [ "$RESULT" = 0 ]
