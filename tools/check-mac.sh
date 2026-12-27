#!/usr/bin/env bash
# What only a Mac can check: the Objective-C compiles, the Mac layer works on real windows and keys, and
# which Mac calls work. Leaves the programs and the probe's report in build/. It moves windows and presses
# keys, so nobody should be using the Mac.
#
#     check-mac.sh          everything
#     check-mac.sh layer    only the Mac layer and the app's bundle
set -euo pipefail
cd "$(dirname -- "$0")/.."
export PATH="$HOME/.blood/bin:$PATH"
mkdir -p build

# All the errors at once, before anything slow.
clang -fsyntax-only -fobjc-arc -Wall -Wextra -Werror mac/*_mac.m mac/trial/trial_mac.m
# The packages in package.lock, which a fresh machine doesn't have yet.
blood pkg fetch
tools/build-trial.sh
status=0
build/trial || status=1
"build/Trial Helper.app/Contents/MacOS/trial" --login || status=1
blood test mac || status=1
# It makes a keychain and uses /Applications, which nobody wants on a Mac of their own.
if [ -n "${CI:-}" ]; then tools/check-app.sh || status=1; fi
# Everything above runs even when something fails, so that one run on a hosted Mac shows it all.
[ $status = 0 ] || exit 1
if [ "${1:-}" = layer ]; then exit; fi

blood test app bridge probe
blood build app.main -o build/contexts-blood
blood build probe.main -o build/probe
build/contexts-blood --check
blood build stage.windows.main -o build/windows
build/windows
build/probe > build/probe.md
cat build/probe.md
