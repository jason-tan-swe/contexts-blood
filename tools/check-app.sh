#!/usr/bin/env bash
# Whether the app can be signed, installed, opened and removed. Only for a hosted Mac: it makes a certificate,
# in a keychain of its own, and uses /Applications.
set -euo pipefail
cd "$(dirname -- "$0")/.."
[ -n "${CI:-}" ] || { echo "check-app.sh is only for hosted Macs" >&2; exit 64; }
installed=/Applications/contexts-blood.app
fail() { echo "check-app: $1" >&2; exit 1; }

export KEYCHAIN="$PWD/build/check.keychain-db"
security create-keychain -p check "$KEYCHAIN"
security unlock-keychain -p check "$KEYCHAIN"
# codesign only looks through the keychains on this list.
security list-keychains -d user -s "$KEYCHAIN" login.keychain-db
trap 'tools/app.sh remove; security delete-keychain "$KEYCHAIN"' EXIT
tools/app.sh certificate
# Stands for the "Always Allow" that a person clicks once.
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k check "$KEYCHAIN" > /dev/null

requirement() { codesign -d -r- "$installed" 2> /dev/null; }
runs() { for _ in $(seq 100); do pgrep -xq contexts-blood && return; sleep 0.1; done; return 1; }

tools/app.sh install
runs || fail "the app doesn't run"
sleep 3
pgrep -xq contexts-blood || fail "the app ended by itself"
first=$(requirement)
echo "$first"
case "$first" in *'certificate leaf'*) ;; *) fail "it isn't signed with the certificate" ;; esac
old=$(pgrep -x contexts-blood)

# The guard runs from the bundle too, and doesn't outlive an app that is forced to stop.
guards() { pgrep -f "$installed/Contents/MacOS/contexts-blood-guard" > /dev/null; }
guards || fail "the guard doesn't run"
kill -9 "$old"
for _ in $(seq 50); do guards || break; sleep 0.1; done
if guards; then fail "the guard outlives the app"; fi
open "$installed"
runs || fail "the app doesn't open again"
old=$(pgrep -x contexts-blood)

# Another build has other code and the same signer, so the permission stays.
echo "<!-- another build -->" >> "app/bundle/Info.plist"
tools/app.sh install
git checkout -q app/bundle/Info.plist
runs || fail "the second build doesn't run"
[ "$(pgrep -x contexts-blood)" != "$old" ] || fail "the first build still runs"
[ "$(requirement)" = "$first" ] || fail "macOS would take the second build for another app"

tools/app.sh remove
[ ! -e "$installed" ] || fail "it is still installed"
if pgrep -xq contexts-blood; then fail "it still runs"; fi
echo "the app installs, opens and goes away"
