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
echo "Built $(app_path "$configuration")"
