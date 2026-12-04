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
  "$js" -e 'const F = require(process.argv[1]); console.log(F[process.argv[2]](process.argv[3], process.argv[4]))' \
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

# The regional format's decimal sign (D-287): the shell's when given one, the
# command's from LC_NUMERIC, through a German locale compiled for the test
# alone (localedef into a folder of its own, read through LOCPATH; glibc then
# looks nowhere else, so the whole locale is German).
check "bytes with a decimal comma (shell)" "$(format bytes 25460000000 ,)" "25,5 GB"
check "memory with a decimal comma (shell)" "$(format memory 2362232012 ,)" "2,2 GB"
check "whole sizes have no sign (shell)" "$(format bytes 4000000000 ,)" "4 GB"
locales=$(mktemp -d)
trap 'rm -rf "$locales"' EXIT
if localedef -i de_DE -f UTF-8 "$locales/de_DE.UTF-8" 2>/dev/null; then
  german() { LOCPATH=$locales LC_ALL=de_DE.UTF-8 "$root/bin/karchy-format-size" "$@"; }
  check "bytes with a decimal comma (command)" "$(german 25460000000)" "25,5 GB"
  check "memory with a decimal comma (command)" "$(german --memory 2362232012)" "2,2 GB"
  check "whole sizes have no sign (command)" "$(german 4000000000)" "4 GB"
else
  echo "skip: the decimal comma of the command (localedef couldn't compile de_DE)"
  [[ -z ${CI:-} ]] || fail=1
fi
check "a locale that isn't there writes a point" "$(env -u LC_ALL LC_NUMERIC=xx_YY.UTF-8 "$root/bin/karchy-format-size" 25460000000 2>/dev/null)" "25.5 GB"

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

# A format's long date for the language's names (D-287): the words it quotes
# in its own language go; then the calendar's month heading and today's day,
# in the format's order. The long dates are Qt 6's for each locale.
while IFS='|' read -r locale long names month day; do
  check "names of $locale" "$(format namesPattern "$long")" "$names"
  check "month heading of $locale" "$(format monthYearFormat "$names")" "$month"
  check "day of the month of $locale" "$(format dayMonthFormat "$names")" "$day"
done <<'DATES'
en_US|dddd, MMMM d, yyyy|dddd, MMMM d, yyyy|MMMM yyyy|MMMM d
en_GB|dddd, d MMMM yyyy|dddd, d MMMM yyyy|MMMM yyyy|d MMMM
de_DE|dddd, d. MMMM yyyy|dddd, d. MMMM yyyy|MMMM yyyy|d. MMMM
es_ES|dddd, d 'de' MMMM 'de' yyyy|dddd, d MMMM yyyy|MMMM yyyy|d MMMM
ru_RU|dddd, d MMMM yyyy 'г'.|dddd, d MMMM yyyy|MMMM yyyy|d MMMM
hu_HU|yyyy. MMMM d., dddd|yyyy. MMMM d., dddd|yyyy. MMMM|MMMM d.
da_DK|dddd 'den' d. MMMM yyyy|dddd d. MMMM yyyy|MMMM yyyy|d. MMMM
ja_JP|yyyy年M月d日dddd|yyyy年M月d日dddd|yyyy年M月|M月d日
ko_KR|yyyy년 MMMM d일 dddd|yyyy년 MMMM d일 dddd|yyyy년 MMMM|MMMM d일
sr_RS|dddd, d. MMMM yyyy.|dddd, d. MMMM yyyy.|MMMM yyyy.|d. MMMM
lt_LT|yyyy 'm'. MMMM d 'd'., dddd|yyyy MMMM d, dddd|yyyy MMMM|MMMM d
lv_LV|dddd, yyyy. 'gada' d. MMMM|dddd, yyyy. d. MMMM|yyyy. MMMM|d. MMMM
eu_ES|yyyy('e')'ko' MMMM'ren' d('a'), dddd|yyyy MMMM d, dddd|yyyy MMMM|MMMM d
DATES
check "quoted punctuation stays" "$(format namesPattern "H:mm:ss (tttt)")" "H:mm:ss (tttt)"
check "a time's word goes" "$(format namesPattern "H:mm:ss 'ч'. tttt")" "H:mm:ss tttt"
check "a format's own digits" "$(format digits "03.12.2026" "۰")" "۰۳.۱۲.۲۰۲۶"
check "western digits stay" "$(format digits "03.12.2026" "0")" "03.12.2026"

((fail == 0)) && echo "format ok"
exit "$fail"
