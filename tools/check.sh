#!/usr/bin/env bash
# Everything that can be checked without a Mac. Run it before every push; CI runs the same file.
set -euo pipefail
cd "$(dirname -- "$0")/.."
export PATH="$HOME/.blood/bin:$PATH"
mkdir -p build

# The packages in package.lock, which a fresh machine doesn't have yet.
blood pkg fetch

blood check
blood lint app bench bridge core mac probe replay stage stage.windows
blood test
# The event queue is shared between threads, so it also runs under the race and memory checkers.
blood test mac/live_tests.blood --release --tsan 2>&1 | grep -v "ld.lld: warning"
blood test mac/live_tests.blood --release --asan 2>&1 | grep -v "ld.lld: warning"

clang -std=gnu11 -Wall -Wextra -Werror -fsanitize=address,undefined mac/filter_test.c mac/filter.c -o build/filter-test
build/filter-test
blood build mac.guard.main -o build/contexts-blood-guard
tools/check-guard.sh

blood build app.main -o build/contexts-blood
build/contexts-blood --print-settings > build/settings.toml
build/contexts-blood --check-settings build/settings.toml > /dev/null
printf 'badges = true\nshow-on = "here"\n' > build/broken.toml
if build/contexts-blood --check-settings build/broken.toml 2> build/broken.log; then echo "a broken settings file passed" >&2; exit 1; fi
grep -q "^build/broken.toml:2: " build/broken.log
# Whole sessions of a user, from scripts.
blood build replay.main -o build/replay
build/replay sessions/*.txt
# Fails when something that the user waits for takes too long or allocates more memory, and when memory grows.
blood build --release bench.main -o build/bench
build/bench
blood build probe.main -o build/probe
# Off macOS the probe has three made-up checks. One of them crashes on purpose.
build/probe 2> build/probe.log > build/probe.md
grep -q "shortcuts put back" build/probe.log
diff - build/probe.md <<'EXPECTED'
## not a Mac

1 of 3 checks work.

| Check | Result | Detail |
|---|---|---|
| Finds the helper | works | a\|b |
| Crashes | **crashes** |  |
| Needs a permission | needs the permission |  |
EXPECTED
for pid in 0 -1 x 4294967295; do
    if build/probe --check 0 "$pid" 2>/dev/null; then echo "the probe accepted process $pid" >&2; exit 1; fi
done

# The pictures of the screens. When a change to the look is meant, put the new ones into docs/pictures.
blood build stage.main -o build/stage
rm -rf build/pictures
mkdir build/pictures
build/stage build/pictures
diff -rq docs/pictures build/pictures || { echo "the screens look different: compare docs/pictures with build/pictures" >&2; exit 1; }
echo "all checks passed"
