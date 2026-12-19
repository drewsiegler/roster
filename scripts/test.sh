#!/bin/bash
# Runs the RosterKit tests, the speed tests, then the tests that run inside the Debug app.
# Usage: scripts/test.sh [extra xcodebuild settings]
set -euo pipefail
source "$(dirname "$0")/common.sh"

echo "== RosterKit tests"
xcrun swift test --package-path "$ROOT/Packages/RosterKit" --scratch-path "$BUILD_DIR/RosterKit"

echo "== Speed tests"
# In a release build, because debug speed means nothing. DEBUG is set only so the fake data is there.
ROSTER_PERFORMANCE=1 xcrun swift test --package-path "$ROOT/Packages/RosterKit" --scratch-path "$BUILD_DIR/RosterKit-Speed" \
  -c release -Xswiftc -enable-testing -Xswiftc -DDEBUG --filter PerformanceTests

echo "== App tests"
# Xcode re-signs the app it tests with extra entitlements, so keep that copy away from
# the one build.sh makes and check-entitlements.sh checks.
DERIVED_DATA="$BUILD_DIR/DerivedData-Tests"
generate_project
run_xcodebuild -configuration Debug test "$@"
echo "All tests passed."
