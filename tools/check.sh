#!/usr/bin/env bash
# Everything that can be checked without a Mac. Run it before every push; CI runs the same file.
set -euo pipefail
cd "$(dirname -- "$0")/.."
export PATH="$HOME/.blood/bin:$PATH"
mkdir -p build

blood check
blood lint app bridge mac probe
blood test
# The event queue is shared between threads, so it also runs under the race and memory checkers.
blood test mac/live_tests.blood --release --tsan 2>&1 | grep -v "ld.lld: warning"
blood test mac/live_tests.blood --release --asan 2>&1 | grep -v "ld.lld: warning"

blood build app.main -o build/contexts-blood
blood build probe.main -o build/probe
# Off macOS the probe has three made-up checks. One of them crashes on purpose.
build/probe 2>/dev/null > build/probe.md
diff - build/probe.md <<'EXPECTED'
## not a Mac

1 of 3 checks work.

| Check | Result | Detail |
|---|---|---|
| Finds the helper | works | a\|b |
| Crashes | **crashes** |  |
| Needs a permission | needs the permission |  |
EXPECTED
echo "all checks passed"
