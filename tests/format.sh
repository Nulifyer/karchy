#!/bin/bash

# How karchy writes a size and a date (D-197): shell/Commons/Format.js for the
# shell and bin/karchy-format-size for the commands give the same text.
#
#   tests/format.sh        (needs node or bun)

set -u
root=$(cd "$(dirname "$0")/.." && pwd)
js=$(command -v bun || command -v node) || { echo "format: node or bun is needed" >&2; exit 2; }
fail=0

check() {
  [[ $2 == "$3" ]] || { echo "FAIL $1: '$2', expected '$3'"; fail=1; }
}

format() {
  "$js" -e 'const F = require(process.argv[1]); console.log(F[process.argv[2]](process.argv[3]))' \
    "$root/shell/Commons/Format.js" "$@"
}

# Files, disks and downloads: decimal units, one decimal at most.
while read -r bytes text; do
  check "bytes $bytes (shell)" "$(format bytes "$bytes")" "$text"
  check "bytes $bytes (command)" "$("$root/bin/karchy-format-size" "$bytes")" "$text"
done <<'SIZES'
0 0 B
999 999 B
1000 1 kB
6144 6 kB
999499 999 kB
999500 1 MB
1234567 1.2 MB
277000000 277 MB
999600000 1 GB
4000000000 4 GB
25460000000 25.5 GB
99960000000 100 GB
819000000000 819 GB
1210000000000 1.2 TB
SIZES

# Memory: binary units, written GB.
while read -r bytes text; do
  check "memory $bytes (shell)" "$(format memory "$bytes")" "$text"
  check "memory $bytes (command)" "$("$root/bin/karchy-format-size" --memory "$bytes")" "$text"
done <<'SIZES'
536870912 512 MB
2362232012 2.2 GB
4294967296 4 GB
17179869184 16 GB
SIZES

"$root/bin/karchy-format-size" x 2>/dev/null && { echo "FAIL: a size that is not a number is accepted"; fail=1; }

# The short date and the clock face's date, from a locale's long format.
while IFS='|' read -r long short day; do
  check "short date of '$long'" "$(format shortDateFormat "$long")" "$short"
  check "day of '$long'" "$(format dayFormat "$long")" "$day"
done <<'DATES'
dddd, MMMM d, yyyy|MMM d, yyyy|dddd, MMMM d
dddd d MMMM yyyy|d MMM yyyy|dddd d MMMM
dddd, d. MMMM yyyy|d. MMM yyyy|dddd, d. MMMM
dddd 'den' d. MMMM yyyy|d. MMM yyyy|dddd 'den' d. MMMM
DATES

((fail == 0)) && echo "format ok"
exit "$fail"
