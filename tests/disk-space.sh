#!/bin/bash
# The low-disk warning's levels (karchy-disk-space level): the two lines,
# their caps on a large disk, and that a level is left only 10 % above its
# line, so a volume hovering at a line doesn't notify again and again.
# Usage: tests/disk-space.sh [checkout]
root=${1:-$(cd "$(dirname "$0")/.." && pwd)}
cmd=$root/bin/karchy-disk-space
fails=0

GB=1000000000 MB=1000000
small=$((16 * GB))   # 5 % = 800 MB, 1 % = 160 MB
large=$((1000 * GB)) # capped: 2 GB and 500 MB

is() {
  local want=$1 got
  shift
  got=$("$cmd" level "$@" 2>&1)
  if [[ $got == "$want" ]]; then echo "ok   $* -> $want"; else echo "FAIL $* -> $got, want $want"; fails=1; fi
}

is none $((900 * MB)) $small
is low $((799 * MB)) $small
is low $((150 * MB + 10 * MB)) $small
is urgent $((159 * MB)) $small
is urgent $((2 * MB)) $small
is urgent 0 $small
is none $((3 * GB)) $large
is low $((1999 * MB)) $large
is low $((501 * MB)) $large
is urgent $((499 * MB)) $large
# Leaving a level takes 10 % more than its line.
is low $((810 * MB)) $small low
is none $((881 * MB)) $small low
is urgent $((170 * MB)) $small urgent
is low $((177 * MB)) $small urgent
is none $((881 * MB)) $small urgent
# Getting worse is never held back.
is urgent $((150 * MB)) $small low
is low $((700 * MB)) $small none
# Bad numbers are refused.
if "$cmd" level x 10 >/dev/null 2>&1; then echo "FAIL a word as a number"; fails=1; else echo "ok   a word as a number is refused"; fi

exit $fails
