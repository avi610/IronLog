#!/bin/sh
# Runs the core tests, and the app build with its UI-module tests, at the same time.
# They use separate build folders, so neither affects the other.
set -eu
cd "$(dirname "$0")/.."
xcodegen generate --quiet

log=$(mktemp)
trap 'rm -f "$log"' EXIT
swift test --package-path Packages/IronLogCore >"$log" 2>&1 &
tests=$!

build_status=0
xcodebuild test -project IronLog.xcodeproj -scheme IronLog \
  -destination "platform=iOS Simulator,name=${IRONLOG_SIMULATOR:-iPhone 18 Pro}" \
  -derivedDataPath DerivedData -quiet || build_status=$?

test_status=0
wait "$tests" || test_status=$?
cat "$log"

if [ "$build_status" -ne 0 ] || [ "$test_status" -ne 0 ]; then
  echo "FAILED: app build and UI tests exit $build_status, core tests exit $test_status"
  exit 1
fi
echo "All checks passed."
