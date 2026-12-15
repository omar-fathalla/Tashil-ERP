#!/usr/bin/env bash
set -euo pipefail

mkdir -p e2e-artifacts
adb logcat -c || true

status=0
patrol test --flavor dev --target integration_test/smoke_test.dart --no-uninstall --verbose || status=$?

adb logcat -d > e2e-artifacts/logcat.txt || true
if [ "$status" -ne 0 ]; then
  adb exec-out screencap -p > e2e-artifacts/emulator-failure.png || true
fi

exit "$status"
