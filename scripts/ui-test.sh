#!/bin/sh
# Drives the real app through the main flows on a temporary simulator, so no existing app data is touched.
# Usage: scripts/ui-test.sh [result bundle path]
set -eu
cd "$(dirname "$0")/.."
xcodegen generate --quiet
device=$(xcrun simctl create "IronLog UI tests $$" "iPhone 18 Pro")
trap 'xcrun simctl delete "$device" >/dev/null 2>&1 || true' EXIT
if [ $# -gt 0 ]; then set -- -resultBundlePath "$1"; fi
xcodebuild test -quiet -project IronLog.xcodeproj -scheme IronLogUITests \
  -destination "platform=iOS Simulator,id=$device" -derivedDataPath DerivedData "$@"
echo "UI flows passed."
