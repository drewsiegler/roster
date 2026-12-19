#!/bin/bash
# Builds the Release app, checks it, and copies it to /Applications/Roster.app (Drew's real copy).
set -euo pipefail
source "$(dirname "$0")/common.sh"

destination=/Applications/Roster.app
if pgrep -qf "^$destination/Contents/MacOS/Roster"; then
  echo "Roster is running. Quit it, then run this again." >&2
  exit 1
fi

"$ROOT/scripts/build.sh" Release
"$ROOT/scripts/check-entitlements.sh" "$(app_path Release)"

# Copy next to the old version first, so a failed copy never leaves half an app.
staged="/Applications/.Roster-installing.app"
rm -rf "$staged"
ditto "$(app_path Release)" "$staged"
rm -rf "$destination"
mv "$staged" "$destination"
echo "Installed $destination"
