#!/bin/bash
# Build, install and launch Counter Check in a headless iOS simulator (no Simulator.app window).
#   ios/CounterCheckApp/scripts/run-sim.sh <sim-udid> [launch args, e.g. -CCShowTouches YES -CCFirestoreCheck YES]
# Env:
#   CC_FIREBASE_PLIST        path to GoogleService-Info.plist (kept outside the repo); without it: device only, sample card
#   CC_DERIVED               derived data folder (default: /tmp/cc-derived)
#   CC_APPCHECK_TOKEN_FILE   file (0600, outside the repo) with the App Check debug token, passed to the app's env
#   CC_CONSOLE               file for the app's stdout (CC-* log lines); default: launch without console capture
#   CC_SKIP_BUILD=1          install the last build only
set -euo pipefail
UDID="${1:?simulator udid}"; shift
HERE="$(cd "$(dirname "$0")/.." && pwd)"
DD="${CC_DERIVED:-/tmp/cc-derived}"
cd "$HERE"
if [ "${CC_SKIP_BUILD:-0}" != 1 ]; then
  command -v xcodegen >/dev/null && xcodegen generate --quiet
  xcodebuild -project CounterCheck.xcodeproj -scheme CounterCheck -destination "id=$UDID" \
    -derivedDataPath "$DD" build CC_FIREBASE_PLIST="${CC_FIREBASE_PLIST:-}" -quiet
fi
xcrun simctl bootstatus "$UDID" -b >/dev/null
APP="$DD/Build/Products/Debug-iphonesimulator/CounterCheck.app"
xcrun simctl install "$UDID" "$APP"
xcrun simctl terminate "$UDID" com.retailbox.countercheck 2>/dev/null || true
if [ -n "${CC_APPCHECK_TOKEN_FILE:-}" ]; then export SIMCTL_CHILD_FIRAAppCheckDebugToken="$(cat "$CC_APPCHECK_TOKEN_FILE")"; fi
if [ -n "${CC_CONSOLE:-}" ]; then
  xcrun simctl launch --console-pty --terminate-running-process "$UDID" com.retailbox.countercheck "$@" > "$CC_CONSOLE" 2>&1 &
  echo "app launched, console → $CC_CONSOLE (pid $!)"
else
  xcrun simctl launch --terminate-running-process "$UDID" com.retailbox.countercheck "$@"
fi
