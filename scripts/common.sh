# Shared by the other scripts. Source it; don't run it.

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# Build output stays out of ~/Documents. iCloud syncs that folder, and the file
# attributes it adds can break code signing.
BUILD_DIR="${ROSTER_BUILD_DIR:-$HOME/Library/Developer/Roster}"
DERIVED_DATA="$BUILD_DIR/DerivedData"

# Xcode may live on the Lennie drive while xcode-select points at the command line tools.
if [[ -z "${DEVELOPER_DIR:-}" && "$(xcode-select -p 2>/dev/null)" != *.app/Contents/Developer ]]; then
  for xcode in /Applications/Xcode.app /Volumes/Lennie/Applications/Xcode.app; do
    if [[ -d "$xcode/Contents/Developer" ]]; then
      export DEVELOPER_DIR="$xcode/Contents/Developer"
      break
    fi
  done
  if [[ -z "${DEVELOPER_DIR:-}" ]]; then
    echo "Can't find Xcode. If it's on the Lennie drive, connect the drive and try again." >&2
    exit 1
  fi
fi

app_path() { echo "$DERIVED_DATA/Build/Products/$1/Roster.app"; }

generate_project() {
  if ! command -v xcodegen >/dev/null; then
    echo "XcodeGen isn't installed. Run: brew install xcodegen" >&2
    exit 1
  fi
  (cd "$ROOT" && xcodegen generate --quiet)
}

# Runs xcodebuild, through xcbeautify if it's installed.
run_xcodebuild() {
  local arguments=(-project "$ROOT/Roster.xcodeproj" -scheme Roster -destination 'platform=macOS'
    -derivedDataPath "$DERIVED_DATA" -allowProvisioningUpdates "$@")
  if command -v xcbeautify >/dev/null; then
    xcodebuild "${arguments[@]}" | xcbeautify
  else
    xcodebuild -quiet "${arguments[@]}"
  fi
}
