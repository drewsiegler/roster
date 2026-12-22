#!/bin/bash
# Builds the app. Usage: scripts/build.sh [Debug|Release] [extra xcodebuild settings]
set -euo pipefail
source "$(dirname "$0")/common.sh"

configuration=Debug
if [[ "${1:-}" == Debug || "${1:-}" == Release ]]; then
  configuration="$1"
  shift
fi

generate_project
run_xcodebuild -configuration "$configuration" build "$@"

# Each build has its own icon, so the real copy and the Debug copy can't be mixed up.
if [[ "$configuration" == Debug ]]; then icon=RosterDebug; else icon=Roster; fi
info="$(app_path "$configuration")/Contents/Info.plist"
found="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIconName' "$info" 2>/dev/null || true)"
if [[ "$found" != "$icon" ]]; then
  echo "The $configuration build should have the icon $icon, but has: ${found:-(none)}" >&2
  exit 1
fi

echo "Built $(app_path "$configuration")"
