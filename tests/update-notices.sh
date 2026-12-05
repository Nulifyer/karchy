#!/bin/bash
# karchy-update-notices (D-232) on a fake clock: a channel whose release file
# says it published 14 days ago or more is quiet, and a hold is recorded per
# package from the check that first held it and is long from 3 days on.
# Usage: tests/update-notices.sh [repo root]
set -uo pipefail
# Days read "18 Nov" in the C locale; a regional format's own order is
# checked below from its date pattern.
export LC_ALL=C
root=$(realpath "${1:-.}")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
pass=0 failures=0
check() { if [[ $2 == "$3" ]]; then pass=$((pass + 1)); else failures=$((failures + 1)); echo "FAIL: $1: got [$2] want [$3]"; fi; }
notices() { "$root/bin/karchy-update-notices" "$@"; }
# This tree's catalogs, in English; month names in the C locale.
export TZ=UTC KARCHY_PATH=$root XDG_CONFIG_HOME=$tmp/config LC_ALL=C
day=86400
t0=1795000000 # 2026-11-18T11:06:40Z

# --- quiet
release() { printf 'VERSION=0.1.3\nCHANNEL=nightly\nCOMMIT=abc\nPUBLISHED=2026-11-18T11:06:40Z\n'; }
q() { release | KARCHY_NOW=$1 notices quiet | jq -r "$2"; }
check "fresh" "$(q $((t0 + 3600)) '[.quiet, .days, .message] | @tsv')" $'false\t0\t'
check "13 days" "$(q $((t0 + 14 * day - 1)) '[.quiet, .days] | @tsv')" $'false\t13'
check "14 days" "$(q $((t0 + 14 * day)) '[.quiet, .days, .channel, .published] | @tsv')" $'true\t14\tnightly\t2026-11-18T11:06:40Z'
check "says so" "$(q $((t0 + 16 * day)) .message)" \
  "karchy's nightly channel has published nothing since 18 Nov, 16 days ago. Updates from Arch keep arriving; karchy's own may be stuck: see github.com/Nulifyer/karchy/actions."
check "title" "$(q $((t0 + 16 * day)) .title)" "karchy's updates have stopped arriving"
check "no PUBLISHED" "$(printf 'VERSION=0.1.0\nCHANNEL=stable\n' | KARCHY_NOW=$t0 notices quiet)" "null"
check "from a file" "$(release >"$tmp/release"; KARCHY_NOW=$((t0 + 20 * day)) notices quiet "$tmp/release" | jq -r .days)" "20"
check "a clock behind" "$(q $((t0 - day)) '[.quiet, .days] | @tsv')" $'false\t0'

# --- hold
rec=$tmp/state/update-hold
h() { local at=$1; shift; KARCHY_NOW=$at notices hold "$rec" --hyprland 0.57.2-2 0.58.0-1 "$@"; }
check "nothing held" "$(h "$t0")" "null"
check "nothing held, no record" "$([[ -e $rec ]] && echo kept || echo none)" "none"
out=$(h "$t0" hyprland hyprpm)
check "first held" "$(jq -r '[.long, .days, .since, .note] | @tsv' <<<"$out")" $'false\t0\t2026-11-18T11:06:40Z\t'
check "message" "$(jq -r .message <<<"$out")" "Hyprland stays at 0.57.2 until karchy's window titlebars support Hyprland 0.58.0"
check "recorded" "$(jq -c . "$rec")" "{\"hyprland\":$t0,\"hyprpm\":$t0}"
# A day later a library joins: Hyprland's time stays, the library's is new.
out=$(h $((t0 + day)) hyprland hyprpm aquamarine)
check "joined" "$(jq -c . "$rec")" "{\"aquamarine\":$((t0 + day)),\"hyprland\":$t0,\"hyprpm\":$t0}"
check "with it" "$(jq -r .message <<<"$out")" "Hyprland stays at 0.57.2, with 1 package that goes with it, until karchy's window titlebars support Hyprland 0.58.0"
check "2 days 23 h" "$(h $((t0 + 3 * day - 1)) hyprland hyprpm aquamarine | jq -r '[.long, .days] | @tsv')" $'false\t2'
out=$(h $((t0 + 3 * day)) hyprland hyprpm aquamarine)
check "3 days" "$(jq -r '[.long, .days, .note] | @tsv' <<<"$out")" $'true\t3\tHeld back for 3 days, since 18 Nov.'
check "notification" "$(jq -r '.title, .body' <<<"$out")" "Hyprland's update is held back
Hyprland stays at 0.57.2, with 1 package that goes with it, until karchy's window titlebars support Hyprland 0.58.0. Held back for 3 days, since 18 Nov: aquamarine, hyprland, hyprpm. Everything else keeps updating."
# The library goes free; the rest stays held, from the same time.
h $((t0 + 4 * day)) hyprland hyprpm >/dev/null
check "left" "$(jq -c . "$rec")" "{\"hyprland\":$t0,\"hyprpm\":$t0}"
# The hold ends: the record goes, and the next hold starts its own clock.
check "ends" "$(h $((t0 + 5 * day)))" "null"
check "record gone" "$([[ -e $rec ]] && echo kept || echo none)" "none"
check "starts again" "$(h $((t0 + 6 * day)) hyprland | jq -r '[.since, .days] | @tsv')" $'2026-11-24T11:06:40Z\t0'
# Without Hyprland's versions it says why without them.
check "no versions" "$(KARCHY_NOW=$t0 notices hold "$tmp/other" glibc | jq -r .message)" \
  "1 package stays as it is, to keep Hyprland and its window titlebars matched"
check "a broken record" "$(echo nonsense >"$tmp/broken"; KARCHY_NOW=$t0 notices hold "$tmp/broken" hyprland | jq -r .since)" "2026-11-18T11:06:40Z"
check "usage" "$(notices hold >/dev/null 2>&1; echo $?)" "2"

# A day of a month in a regional format's order, from glibc's date_fmt.
day_month() {
  python3 -I -c 'import importlib.machinery as m, importlib.util as u, sys; l = m.SourceFileLoader("n", sys.argv[1]); n = u.module_from_spec(u.spec_from_loader("n", l)); l.exec_module(n); print(n.day_month(sys.argv[2]))' "$root/bin/karchy-update-notices" "$1" 2>/dev/null
}
check "German: 3. Nov" "$(day_month '%a %-d. %b %H:%M:%S %Z %Y')" "%-d. %b"
check "US English: Nov 3" "$(day_month '%a %b %e %r %Z %Y')" "%b %-d"
check "French: 3 nov." "$(day_month '%a %d %b %Y %T %Z')" "%-d %b"
check "Japanese: 11月 3日" "$(day_month '%Y年 %b %e日 %A %H:%M:%S %Z')" "%b %-d日"
check "Chinese: 11月 3日" "$(day_month '%Y年 %m月 %d日 %A %H:%M:%S %Z')" "%-m月 %-d日"
check "a pattern with no day" "$(day_month '%H:%M')" "%-d %b"

echo "update-notices: $pass passed, $failures failed"
((failures == 0))
