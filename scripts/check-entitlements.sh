#!/bin/bash
# Checks a built app against the privacy rules in CLAUDE.md.
# Usage: scripts/check-entitlements.sh [path to .app]   (default: the Debug build)
set -euo pipefail
source "$(dirname "$0")/common.sh"

app="${1:-$(app_path Debug)}"
failures=0
fail() { echo "FAIL: $1"; failures=$((failures + 1)); }

if [[ ! -d "$app" ]]; then
  echo "There's no app at $app. Run scripts/build.sh first." >&2
  exit 1
fi

info="$app/Contents/Info.plist"
bundle_id="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$info")"
echo "Checking $app ($bundle_id)"

# The signature
codesign --verify --strict --deep "$app" 2>/dev/null || fail "The code signature isn't valid."
signature="$(codesign -d --verbose=2 "$app" 2>&1)"
grep -q 'flags=.*runtime' <<<"$signature" || fail "Hardened Runtime is off."

# Entitlements: only the allowed ones, and the sandbox must be on.
# Anything that isn't clearly a Debug build is held to the Release rules.
entitlements="$(codesign -d --entitlements - --xml "$app" 2>/dev/null || true)"
keys="$(xmllint --nonet --xpath '/plist/dict/key/text()' - <<<"$entitlements" 2>/dev/null || true)"
sandbox="$(xmllint --nonet --xpath 'name(/plist/dict/key[.="com.apple.security.app-sandbox"]/following-sibling::*[1])' - <<<"$entitlements" 2>/dev/null || true)"
[[ "$sandbox" == true ]] || fail "The App Sandbox is off."

while IFS= read -r key; do
  case "$key" in
    '') ;;
    com.apple.security.app-sandbox) ;;
    com.apple.security.files.user-selected.read-write) ;;
    com.apple.security.files.bookmarks.app-scope) ;;
    com.apple.application-identifier | com.apple.developer.team-identifier) ;; # added by Xcode when signing
    keychain-access-groups)
      # Only Roster's own group: <team ID>.<bundle ID>, and nothing shared with another app.
      groups="$(xmllint --nonet --xpath '/plist/dict/key[.="keychain-access-groups"]/following-sibling::*[1]/string/text()' - <<<"$entitlements" 2>/dev/null || true)"
      team="$(sed -n 's/^TeamIdentifier=//p' <<<"$signature")"
      [[ "$groups" == "$team.$bundle_id" ]] || fail "keychain-access-groups must list only $team.$bundle_id, but has: $groups" ;;
    com.apple.security.get-task-allow)
      [[ "$bundle_id" == *.debug ]] || fail "get-task-allow is only allowed in Debug builds." ;;
    com.apple.security.network*) fail "Network entitlement: $key" ;;
    *) fail "Entitlement that isn't on the allowed list: $key" ;;
  esac
done <<<"$keys"

# Nothing outside the app can open it.
if /usr/libexec/PlistBuddy -c 'Print :CFBundleURLTypes' "$info" >/dev/null 2>&1; then
  fail "Info.plist declares a URL scheme (CFBundleURLTypes)."
fi

# The system SQLite can't be mixed with SQLCipher.
while IFS= read -r binary; do
  if otool -L "$binary" 2>/dev/null | grep -q 'libsqlite3'; then
    fail "The system SQLite is linked by $(basename "$binary")."
  fi
done < <(find "$app/Contents" -type f -perm +111)

# No networking or address book code
if matches="$(grep -rnE 'URLSession|NWConnection|import Network|import Contacts|CNContact' \
  "$ROOT/App" "$ROOT/Packages/RosterKit/Sources")"; then
  fail "Source code uses something that isn't allowed:"
  echo "$matches"
fi

echo "Entitlements:"
sed 's/^/  /' <<<"${keys:-(none)}"
if ((failures > 0)); then
  echo "$failures check(s) failed."
  exit 1
fi
echo "All checks passed."
