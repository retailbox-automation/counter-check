#!/bin/bash
# Run the recorded walkthrough UI test in a headless simulator (no Simulator.app window):
#   ios/CounterCheckApp/scripts/walkthrough.sh <sim-udid> <out-dir>
# The test taps through the app like a person (WalkthroughUITests); the screen is recorded with simctl and the app's
# log lines (counts only) are captured from the unified log.
# Env:
#   CC_FIREBASE_PLIST        GoogleService-Info.plist (outside the repo); without it the app runs on the device only
#   CC_APPCHECK_TOKEN_FILE   file (0600, outside the repo) with the App Check debug token
#   CC_DERIVED               derived data folder (default: /tmp/cc-derived)
#   CC_UI_CLOUD=1            actually send the cloud request (one Gemini call through Firebase AI Logic)
#   CC_UI_SAMPLE=1           use "Try the sample sheet" instead of picking the photo in Photos
#   CC_UI_PAUSE=<s>          pause between steps for the recording (default 0.8)
#   CC_SHEET_IMAGE           image to put into the simulator's Photos first (default: the sample sheet)
#   CC_BUILD=1               build for testing first
#   CC_UI_VEHICLE=<text>     pick that car in the menu first (e.g. RAV4)
#   CC_UI_CHARGES=<n>        check the group titles on screen B: n printed charges counted apart (0: none mention one)
#   CC_UI_TEST=<name>        test method (default testWalkthrough; testUnpricedSheet for a sheet without line prices)
set -euo pipefail
UDID="${1:?simulator udid}"; OUT="${2:?output dir}"
HERE="$(cd "$(dirname "$0")/.." && pwd)"
DD="${CC_DERIVED:-/tmp/cc-derived}"
mkdir -p "$OUT"
cd "$HERE"
if [ "${CC_BUILD:-0}" = 1 ]; then
  command -v xcodegen >/dev/null && xcodegen generate --quiet
  xcodebuild -project CounterCheck.xcodeproj -scheme CounterCheck -destination "id=$UDID" -derivedDataPath "$DD" \
    CC_FIREBASE_PLIST="${CC_FIREBASE_PLIST:-}" build-for-testing -quiet
fi
xcrun simctl boot "$UDID" 2>/dev/null || true
xcrun simctl bootstatus "$UDID" -b >/dev/null
xcrun simctl ui "$UDID" appearance dark || true
xcrun simctl status_bar "$UDID" override --time "9:41" --batteryState charged --batteryLevel 100 --wifiBars 3 --cellularBars 4 || true
xcrun simctl addmedia "$UDID" "${CC_SHEET_IMAGE:-$HERE/CounterCheck/Resources/sample-sheet-lexus_rx-350_2024_20000.jpg}"
XCTESTRUN=$(ls "$DD"/Build/Products/CounterCheck_*.xctestrun | head -1)
export TEST_RUNNER_CC_UI_CLOUD="${CC_UI_CLOUD:-0}" TEST_RUNNER_CC_UI_SAMPLE="${CC_UI_SAMPLE:-0}" TEST_RUNNER_CC_UI_PAUSE="${CC_UI_PAUSE:-0.8}" \
  TEST_RUNNER_CC_UI_VEHICLE="${CC_UI_VEHICLE:-}" TEST_RUNNER_CC_UI_CHARGES="${CC_UI_CHARGES:-}"
if [ -n "${CC_APPCHECK_TOKEN_FILE:-}" ]; then export TEST_RUNNER_FIRAAppCheckDebugToken="$(cat "$CC_APPCHECK_TOKEN_FILE")"; fi
xcrun simctl spawn "$UDID" log stream --level info --style compact \
  --predicate 'subsystem == "com.retailbox.countercheck"' > "$OUT/app-log.txt" 2>&1 &
LOGPID=$!
xcrun simctl io "$UDID" recordVideo --codec h264 --force "$OUT/walkthrough.mp4" > "$OUT/record.txt" 2>&1 &
RECPID=$!
sleep 2
set +e
xcodebuild test-without-building -xctestrun "$XCTESTRUN" -destination "id=$UDID" \
  -only-testing:CounterCheckUITests/WalkthroughUITests/${CC_UI_TEST:-testWalkthrough} -resultBundlePath "$OUT/result.xcresult" > "$OUT/xcodebuild.txt" 2>&1
RC=$?
set -e
sleep 1
kill -INT "$RECPID" 2>/dev/null || true
wait "$RECPID" 2>/dev/null || true
kill "$LOGPID" 2>/dev/null || true
grep -E "Test Case|passed|failed|error:" "$OUT/xcodebuild.txt" | tail -12
echo "rc=$RC video=$OUT/walkthrough.mp4 log=$OUT/app-log.txt"
exit $RC
