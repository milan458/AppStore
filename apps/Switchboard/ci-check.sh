#!/usr/bin/env bash
# Run by CI after the app is bundled: unit tests.
set -uo pipefail
cd "$(dirname "$0")"
swift test --scratch-path .build-tests 2>&1 | grep -vE "^\[[0-9]+/[0-9]+\]|Test Case .* (started|passed)" | tail -60
exit "${PIPESTATUS[0]}"
