#!/bin/zsh
# Launches the built app and checks it end to end through its log: it starts, applies Apple's scale when
# the CLI changes the setting, refuses a second copy, and restores the screen on SIGTERM.
# Briefly dims the screen. Usage: scripts/build-app.sh && scripts/smoke-test.sh
set -uo pipefail
cd "$(dirname "$0")/.."
app=build/WhitePoint.app
cli=$app/Contents/Helpers/whitepoint
domain=dev.wahajahmed.WhitePoint
if pgrep -x WhitePoint > /dev/null; then
    echo "WhitePoint is already running. Quit it first, then run this again." >&2
    exit 2
fi
logfile=$(mktemp)
failures=0

check() {  # check <description> <command...>
    if "${@:2}"; then echo "ok   $1"; else echo "FAIL $1"; failures=$((failures + 1)); fi
}
running() { pgrep -f "$PWD/$app/Contents/MacOS/WhitePoint" > /dev/null; }
logged() { grep -q "$1" "$logfile"; }
not() { ! "$@"; }

was_on=$($cli status | grep -q ": on" && echo on || echo off)
was_intensity=$(defaults read $domain intensity 2> /dev/null || echo 0.8)

/usr/bin/log stream --style compact --level info --predicate 'subsystem == "dev.wahajahmed.WhitePoint"' > "$logfile" &
log_pid=$!
sleep 2

$cli off > /dev/null
open -g "$app"
sleep 2
check "app is running 2 s after launch" running

$cli set 80 > /dev/null && $cli on > /dev/null
sleep 1
check "on at 80% applies scale 0.24" logged "applied scale 0.24"
$cli set 50 > /dev/null
sleep 1
check "50% applies scale 0.525" logged "applied scale 0.525"

$cli off > /dev/null
sleep 2
applied=$(grep -c "applied scale" "$logfile")
notifyutil -p $domain.settingsChanged
sleep 2
check "while off it leaves the screen alone" test "$(grep -c "applied scale" "$logfile")" = "$applied"
$cli on > /dev/null
sleep 1

open -g -n "$app"
sleep 2
check "a second copy quits by itself" test "$(pgrep -f "$PWD/$app/Contents/MacOS/WhitePoint" | wc -l | tr -d ' ')" = 1
check "the second copy did not restore the screen" not logged "restored stock screen"

pkill -TERM -f "$PWD/$app/Contents/MacOS/WhitePoint"
sleep 2
check "SIGTERM quits the app" not running
check "quitting restores the stock screen" logged "restored stock screen"

kill $log_pid
defaults write $domain intensity -float "$was_intensity" && $cli "$was_on" > /dev/null
rm -f "$logfile"
echo "$failures failure(s)"
exit $((failures > 0))
