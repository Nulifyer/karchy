#!/bin/bash
# karchy-update-check's two warnings (D-232) against stand-ins for the
# repositories, pacman and the notifications, on a fake clock: a channel
# that has published nothing for 14 days, and a hold of 3 days, are each
# announced once, kept in updates.json for the bar and taken back when they
# end; --quiet announces nothing; an unreachable channel keeps what was known.
# Usage: tests/update-check.sh [repo root]
set -uo pipefail
# Notices write days as the C locale does ("18 Nov"); tests/update-notices.sh
# checks the regional formats' own order.
export LC_ALL=C
root=$(realpath "${1:-.}")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
pass=0 failures=0
check() { if [[ $2 == "$3" ]]; then pass=$((pass + 1)); else failures=$((failures + 1)); echo "FAIL: $1: got [$2] want [$3]"; fi; }

export FAKE=$tmp/fake XDG_STATE_HOME=$tmp/state TMPDIR=$tmp TZ=UTC
mkdir -p "$FAKE" "$tmp/bin"
stub() { printf '#!/bin/bash\n%s\n' "$2" >"$tmp/bin/$1"; chmod +x "$tmp/bin/$1"; }
stub checkupdates '[[ -s $FAKE/updates ]] || exit 2; cat "$FAKE/updates"'
stub paru 'exit 0'
stub vercmp '[[ $1 == "$2" ]] && echo 0 || { [[ $(printf "%s\n" "$1" "$2" | sort -V | tail -n 1) == "$1" ]] && echo 1 || echo -1; }'
stub pacman 'case $1 in -Slq) echo karchy ;; -Q) echo "hyprland 0.57.2-2" ;; -Spdd) echo 0.58.0-1 ;; esac'
stub curl '[[ -e $FAKE/offline ]] && exit 7; cat "$FAKE/release"'
stub karchy-update-hold 'cat "$FAKE/held" 2>/dev/null; true'
# karchy-notification-send [-g G] [-t MS] TITLE [BODY] [--action LABEL COMMAND...];
# Its -t and -u go to $FAKE/options as "TITLE|-t MS -u URGENCY".
stub karchy-notification-send 'options=""; while [[ ${1:-} == -* && $1 != --action ]]; do [[ $1 != -t && $1 != -u ]] || options+=" $1 $2"; shift 2; done
title=$1 body=""; shift; [[ ${1:-} == --action ]] || { body=${1:-}; shift; }
echo "$title|${options# }" >>"$FAKE/options"
echo "send $title|$body" >>"$FAKE/log"; [[ ${1:-} != --action ]] || echo "action $2|${*:3}" >>"$FAKE/log"'
# karchy-shell -q notifications withdraw TITLE
stub karchy-shell 'echo "$3 $4" >>"$FAKE/log"'
# The checkout's catalogs, whatever this machine runs.
export KARCHY_PATH=$root
export PATH="$tmp/bin:$root/bin:$PATH"
printf 'Server = https://example.org/repo-nightly\n# channel=nightly\n' >"$tmp/karchy-server"
printf 'VERSION=0.1.3\n' >"$tmp/installed"
export KARCHY_SERVER_CONF=$tmp/karchy-server KARCHY_RELEASE_FILE=$tmp/installed

day=86400 t0=1795000000 # 2026-11-18T11:06:40Z
published() { printf 'VERSION=0.1.3\nCHANNEL=nightly\nCOMMIT=abc\nPUBLISHED=%s\n' "$1" >"$FAKE/release"; }
run() { : >"$FAKE/log"; KARCHY_NOW=$1 "$root/bin/karchy-update-check" "${@:2}" >/dev/null 2>&1; echo $?; }
log() { cat "$FAKE/log"; }
state() { jq -r "$1" "$XDG_STATE_HOME/karchy/updates.json"; }

# A channel that published today, nothing held: nothing said.
published 2026-11-18T11:06:40Z
check "fresh runs" "$(run $t0)" "0"
check "fresh says nothing" "$(log)" ""
check "fresh state" "$(state '[.quiet.quiet, .held] | @tsv')" $'false\t'

# 14 days on: one notification, then not again.
run $((t0 + 14 * day)) >/dev/null
check "quiet announced" "$(log)" "send karchy's updates have stopped arriving|karchy's nightly channel has published nothing since 18 Nov, 14 days ago. Updates from Arch keep arriving; karchy's own may be stuck: see github.com/Nulifyer/karchy/actions.
action Open build status|xdg-open https://github.com/Nulifyer/karchy/actions"
check "quiet kept for the bar" "$(state '[.quiet.quiet, .quiet.days] | @tsv')" $'true\t14'
check "printed without the bookkeeping" "$(KARCHY_NOW=$((t0 + 14 * day)) "$root/bin/karchy-update-check" 2>/dev/null | jq -r 'has("quiet_notified")')" "false"
run $((t0 + 15 * day)) >/dev/null
check "once per stall" "$(log)" ""
# Unreachable: the stall stays known, nothing is taken back.
touch "$FAKE/offline"
run $((t0 + 16 * day)) >/dev/null
check "offline keeps it" "$(log)|$(state .quiet.quiet)" "|true"
rm "$FAKE/offline"
# It publishes again: the notification is taken back.
published 2026-12-04T11:00:00Z
run $((t0 + 16 * day)) >/dev/null
check "taken back" "$(log)" "withdraw karchy's updates have stopped arriving"
check "not quiet" "$(state .quiet.quiet)" "false"
# A later stall is a new one; --quiet waits for the timer's run.
run $((t0 + 31 * day)) --quiet >/dev/null
check "--quiet says nothing" "$(log)" ""
run $((t0 + 31 * day)) >/dev/null
check "a new stall" "$(log | head -n 1 | cut -d'|' -f1)" "send karchy's updates have stopped arriving"

# A hold: recorded at the first check that sees it, announced at 3 days.
published 2026-12-20T00:00:00Z
t1=$((t0 + 32 * day))
printf 'hyprland 0.57.2-2 -> 0.58.0-1\nhyprpm 0.57.2-2 -> 0.58.0-1\nfirefox 1 -> 2\n' >"$FAKE/updates"
printf 'hyprland\nhyprpm\n' >"$FAKE/held"
run $t1 >/dev/null
check "hold seen" "$(state '[.held.long, (.held.packages | join(","))] | @tsv')" $'false\thyprland,hyprpm'
check "hold not yet said" "$(log | grep -c 'held back' || true)" "0"
run $((t1 + 3 * day)) >/dev/null
check "hold announced" "$(log | grep 'held back')" "send Hyprland's update is held back|Hyprland stays at 0.57.2 until karchy's window titlebars support Hyprland 0.58.0. Held back for 3 days, since 20 Dec: hyprland, hyprpm. Everything else keeps updating."
check "hold action" "$(log | grep '^action')" "action Open Updates|karchy-updates"
run $((t1 + 4 * day)) >/dev/null
check "hold once" "$(log | grep -c 'held back' || true)" "0"
# The titlebars catch up: nothing held, the record and the notification go.
rm "$FAKE/held"
run $((t1 + 5 * day)) >/dev/null
check "hold taken back" "$(log)" "withdraw Hyprland's update is held back"
check "record gone" "$([[ -e $XDG_STATE_HOME/karchy/update-hold ]] && echo kept || echo none)|$(state .held)" "none|null"

# A new release: announced once with Update now. It times out as a normal
# notification does, which leaves it waiting in the panel with its button.
published 2027-01-01T00:00:00Z
sed -i 's/^VERSION=.*/VERSION=0.1.4/' "$FAKE/release"
: >"$FAKE/options"
run $((t1 + 6 * day)) >/dev/null
check "release announced" "$(log)" "send karchy 0.1.4 is available|
action Update now|karchy-launch-floating-terminal-with-presentation karchy-update"
check "release times out and waits" "$(cat "$FAKE/options")" "karchy 0.1.4 is available|-u normal"

echo "update-check: $pass passed, $failures failed"
((failures == 0))
