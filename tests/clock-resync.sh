#!/bin/bash
# The clock after the computer wakes or the system clock is set: the timers
# behind the bar label and the calendar (shell/plugins/panels/clock/WallClock)
# don't count during sleep, so a user timer that fires when the system clock
# jumps (karchy-clock-resync.timer) asks the shell to read the time again.
# This checks the units, and in tools/shell-render.d/ClockResyncGallery.qml
# that a clock left on an old time shows the present one after the call.
# Needs quickshell; about 5 s.
# Usage: tests/clock-resync.sh
set -u
root=$(cd "$(dirname "$0")/.." && pwd)
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
pass=0 fail=0

check() {
  if [[ $2 == "$3" ]]; then
    pass=$((pass + 1))
  else
    fail=$((fail + 1))
    printf 'FAIL %s\n  got:      %s\n  expected: %s\n' "$1" "$2" "$3"
  fi
}

units=$root/default/systemd/user
check "the timer fires when the system clock jumps" "$(grep -c '^OnClockChange=yes$' "$units/karchy-clock-resync.timer")" "1"
check "the timer fires when the timezone changes" "$(grep -c '^OnTimezoneChange=yes$' "$units/karchy-clock-resync.timer")" "1"
check "the session starts the timer" "$(readlink "$units/graphical-session.target.wants/karchy-clock-resync.timer")" "../karchy-clock-resync.timer"
check "the service asks the shell, and a shell that isn't up is no failure" \
  "$(grep '^ExecStart=' "$units/karchy-clock-resync.service")" "ExecStart=/usr/bin/karchy-shell -q karchy.clock resync"
check "the shell answers that call on every bar" \
  "$(grep -c 'function resync(): void { root.broadcast("resync") }' "$root/shell/plugins/panels/clock/BarWidget.qml")" "1"
if command -v systemd-analyze >/dev/null; then
  check "the units are valid" "$(systemd-analyze --user verify "$units/karchy-clock-resync.timer" "$units/karchy-clock-resync.service" 2>&1 \
    | grep -v 'Command .* is not executable' | grep -c .)" "0"
fi

got=$("$root/tools/shell-render" --out "$out" --wait 300 ../tools/shell-render.d/ClockResyncGallery.qml clock:0x0 2>&1 \
  | sed -n 's/^ *clock /clock /p' | sed 's/ *$//')
check "a clock left on an old time shows the present one" "$got" "clock stale 2001
clock resynced true true true"

echo "clock-resync: $pass passed, $fail failed"
((fail == 0))
