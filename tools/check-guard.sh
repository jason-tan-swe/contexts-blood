#!/usr/bin/env bash
# Whether the guard puts the shortcuts back however the app ends. Off macOS a shortcut that is off is a file
# in $HOME/off. tools/check.sh runs this after building the guard.
set -euo pipefail
cd "$(dirname -- "$0")/.."
guard=$PWD/build/contexts-blood-guard
HOME=$(mktemp -d)
export HOME
trap 'exec 2>/dev/null; kill -9 $(jobs -p); wait; rm -rf "$HOME"' EXIT
record="$HOME/Library/Application Support/contexts-blood/shortcuts"

expect() { # expect "WHAT IS OFF" "WHEN"
    for _ in $(seq 100); do
        [ "$(ls "$HOME/off" | sort -n | xargs)" = "$1" ] && return
        sleep 0.05
    done
    echo "check-guard: $2: off are '$(ls "$HOME/off" | xargs)', not '$1'" >&2
    exit 1
}
# The guard answers after it switched, so an answer can come a moment after "expect" is content.
answered() { # answered "ANSWERS"
    for _ in $(seq 100); do
        [ "$(cat "$HOME/answers")" = "$1" ] && return
        sleep 0.05
    done
    echo "check-guard: answers: $(cat "$HOME/answers")" >&2
    exit 1
}
forced() { for pid; do kill -9 "$pid"; wait "$pid" 2>/dev/null || true; done; }
fresh() { rm -rf "${HOME:?}"/*; mkdir "$HOME/off"; mkfifo "$HOME/orders"; }
# A guard, and an app that holds its input open and has sent it the orders in $1.
start() {
    "$guard" < "$HOME/orders" > "$HOME/answers" & guard_pid=$!
    ORDERS=$1 bash -c 'printf "$ORDERS" > "$HOME/orders.text"; exec 3> "$HOME/orders"; cat "$HOME/orders.text" >&3; exec sleep 60' & app_pid=$!
}

fresh; start '1 0\n64 0\n'
expect "1 64" "the app switched two off"
answered $'ready\n1 0 1\n64 0 1'
kill "$app_pid"; expect "" "the app quit"
wait "$guard_pid"
! grep -q . "$record" || { echo "check-guard: something is still on record" >&2; exit 1; }

fresh; start '1 0\n2 0\n'
expect "1 2" "before the app is killed"
forced "$app_pid"; expect "" "the app was killed"

fresh; touch "$HOME/off/64"; start '64 0\n1 0\n60 0\n60 1\n'
expect "1 64" "one was off before, and one is on again"
answered $'ready\n64 0 0\n1 0 1\n60 0 1\n60 1 1'
forced "$app_pid"; expect "64" "what was off before stays off"

fresh; touch "$HOME/off/64"; start '64 1\n'
expect "" "the app switched one on"
forced "$app_pid"; expect "64" "it is off again after the app"

for signal in TERM INT HUP; do
    fresh; start '1 0\n'
    expect "1" "before the guard is stopped"
    kill -s $signal "$guard_pid"; expect "" "the guard was stopped by $signal"
done

# The app starts the guard from a thread that blocks signals.
fresh; perl -MPOSIX -e 'sigprocmask(SIG_BLOCK, POSIX::SigSet->new(SIGTERM)); exec @ARGV' "$guard" < "$HOME/orders" > /dev/null & guard_pid=$!
exec 5> "$HOME/orders"
echo '1 0' >&5; expect "1" "a guard that began with signals blocked"
kill "$guard_pid"; expect "" "it was stopped"
exec 5>&-

# The app dies before it reads the answer.
fresh; mkfifo "$HOME/ignored"
"$guard" < "$HOME/orders" > "$HOME/ignored" & guard_pid=$!
exec 5> "$HOME/orders" 6< "$HOME/ignored"
read -r -u 6 word; [ "$word" = ready ]
exec 6>&-; echo '1 0' >&5; sleep 0.2
exec 5>&-; expect "" "nobody reads the answers"

# An app that starts while the last one's guard is still there.
fresh; start '1 0\n'; expect "1" "before a quick restart"
first_app=$app_pid; mkfifo "$HOME/more"
"$guard" < "$HOME/more" > /dev/null & guard_pid=$!
exec 5> "$HOME/more"
echo '2 0' >&5; sleep 0.3; expect "1" "the new guard waits"
forced "$first_app"; expect "2" "it takes over"
exec 5>&-; expect "" "after a quick restart"

# One that can't be put back stays on record. A folder can't be unlinked.
fresh; start '1 0\n'; expect "1" "before it can't be put back"
rm "$HOME/off/1"; mkdir "$HOME/off/1"
forced "$app_pid"; status=0; wait "$guard_pid" || status=$?
[ "$status" = 1 ] || { echo "check-guard: it couldn't put one back and ended with $status" >&2; exit 1; }
rmdir "$HOME/off/1"; touch "$HOME/off/1"
"$guard" --restore; expect "" "it is put back later"

fresh; start '1 0\n64 0\n'
expect "1 64" "before both are killed"
forced "$guard_pid" "$app_pid"
expect "1 64" "both were killed"
"$guard" --restore; expect "" "the restore command"

fresh; touch "$HOME/off/60"; start '1 0\n2 0\n60 1\n'
expect "1 2" "before both are killed again"
forced "$guard_pid" "$app_pid"
"$guard" --restore; expect "60" "what was off is off again"
fresh; start '1 0\n2 0\n'
expect "1 2" "before both are killed once more"
forced "$guard_pid" "$app_pid"
start '27 0\n'; expect "27" "the next start"
# While the app runs, the command works too, and a second guard changes nothing.
"$guard" --restore; expect "" "the restore command beside a running app"
status=0; echo '1 0' | "$guard" > /dev/null || status=$?
[ "$status" = 2 ] || { echo "check-guard: a second guard ended with $status" >&2; exit 1; }
expect "" "a second guard"

fresh; start 'x\n999 0\n-1 0\n1\n\n1 0\n'
expect "1" "orders that make no sense"
forced "$app_pid"; expect "" "after orders that make no sense"

# Orders can arrive in pieces.
fresh; (printf '1 0\n2'; sleep 0.2; printf ' 0\n'; sleep 0.5) | "$guard" > "$HOME/answers" || true
[ "$(cat "$HOME/answers")" = $'ready\n1 0 1\n2 0 1' ] || { echo "check-guard: answers to pieces: $(cat "$HOME/answers")" >&2; exit 1; }

# Without a record, a killed guard would leave Command-Tab off for good.
fresh; mkdir -p "$record"; status=0; echo '1 0' | "$guard" > /dev/null || status=$?
[ "$status" = 1 ] || { echo "check-guard: without a record the guard ended with $status" >&2; exit 1; }
expect "" "without a record"

fresh; answers=$(trap '' XFSZ; ulimit -f 0; echo '1 0' | "$guard" || true)
[ "$answers" = $'ready\n1 1 1' ] || { echo "check-guard: with a record that can't be written: $answers" >&2; exit 1; }
