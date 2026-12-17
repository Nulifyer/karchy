#!/bin/bash
# karchy-tray-context-menu, which the bar runs for a right click on a tray
# icon whose app publishes no menu (a Windows app under Wine), against
# stand-ins for busctl, hyprctl and xrandr:
#   - the app is asked to open its menu (StatusNotifierItem.ContextMenu) at
#     the pointer, carried over from Hyprland's layout to where Xwayland has
#     the monitor, a turned and scaled one too; at the X screen's corner when
#     Hyprland or Xwayland can't say
#   - an item at a path of its own is found
#   - nothing opens when two items have the Id, when an app that doesn't
#     answer runs Wine's loader (also one an update replaced), when no item
#     has the Id, or when no tray is running; an app that doesn't answer and
#     runs something else holds nothing up
# No D-Bus and no desktop is used. Needs jq.
# Usage: tests/tray-context-menu.sh
set -u
root=$(cd "$(dirname "$0")/.." && pwd)
t=$(mktemp -d)
pids=()
# shellcheck disable=SC2329 # run by the EXIT trap
cleanup() {
  (( ${#pids[@]} == 0 )) || kill -KILL "${pids[@]}" 2>/dev/null
  rm -rf "$t"
}
trap cleanup EXIT
mkdir -p "$t/bin" "$t/tray"
fails=0
pass() { echo "ok: $1"; }
fail() { echo "FAIL: $1"; fails=$(( fails + 1 )); }

# busctl from files in $TRAY: `registered`, the watcher's list as JSON (none:
# no tray); `id/<bus name>`, an item's Id (none: the app doesn't answer);
# `pid/<bus name>`, its process. Each ContextMenu call is a line in `opened`.
cat >"$t/bin/busctl" <<'SH'
#!/bin/bash
words=()
for word in "$@"; do [[ $word == --* ]] || words+=("$word"); done
case "${words[0]} ${words[3]:-} ${words[4]:-}" in
  "get-property "*)
    [[ -f $TRAY/registered ]] || exit 1
    printf '{"type":"as","data":%s}\n' "$(cat "$TRAY/registered")"
    ;;
  "call org.freedesktop.DBus.Properties GetAll")
    [[ -f $TRAY/id/${words[1]} ]] || exit 1
    printf '{"type":"a{sv}","data":[{"Id":{"type":"s","data":"%s"},"Status":{"type":"s","data":"Active"}}]}\n' "$(cat "$TRAY/id/${words[1]}")"
    ;;
  "call org.freedesktop.DBus GetConnectionUnixProcessID")
    [[ -f $TRAY/pid/${words[6]} ]] || exit 1
    echo "u $(cat "$TRAY/pid/${words[6]}")"
    ;;
  "call org.kde.StatusNotifierItem ContextMenu")
    echo "${words[1]} ${words[2]} ${words[6]} ${words[7]}" >>"$TRAY/opened"
    ;;
  *) echo "busctl stand-in: $*" >&2; exit 1 ;;
esac
SH
# The pointer near the bottom of DP-2: a 3840x2160 monitor at scale 2, turned
# a quarter, to the right of a 1920x1080 one. Hyprland gives its mode's size
# unturned, Xwayland the turned one, unscaled.
cat >"$t/bin/hyprctl" <<'SH'
#!/bin/bash
[[ -z ${NO_HYPRLAND:-} ]] || exit 1
case $1 in
  cursorpos) echo '{"x": 2600, "y": 1700}' ;;
  monitors) echo '[{"name": "DP-1", "x": 0, "y": 0, "width": 1920, "height": 1080, "scale": 1, "transform": 0},
                   {"name": "DP-2", "x": 1920, "y": 0, "width": 3840, "height": 2160, "scale": 2, "transform": 1}]' ;;
esac
SH
cat >"$t/bin/xrandr" <<'SH'
#!/bin/bash
[[ -z ${NO_XRANDR:-} ]] || exit 1
printf 'Monitors: 2\n 0: +DP-1 1920/530x1080/300+0+0  DP-1\n 1: +DP-2 2160/340x3840/600+1920+0  DP-2\n'
SH
chmod +x "$t/bin/busctl" "$t/bin/hyprctl" "$t/bin/xrandr"

# The tray: `<bus name>[/<path>] <Id, or - for an app that doesn't answer> [pid]` a line.
tray() {
  rm -rf "$t/tray"
  mkdir -p "$t/tray/id" "$t/tray/pid"
  local listed=() entry id pid name
  while read -r entry id pid; do
    [[ -n $entry ]] || continue
    listed+=("$entry")
    name=${entry%%/*}
    [[ $id == - ]] || echo "$id" >"$t/tray/id/$name"
    [[ -z $pid ]] || echo "$pid" >"$t/tray/pid/$name"
  done
  if (( ${#listed[@]} > 0 )); then
    jq -cn '$ARGS.positional' --args "${listed[@]}" >"$t/tray/registered"
  fi
}
menu() { TRAY=$t/tray PATH=$t/bin:$PATH "$root/bin/karchy-tray-context-menu" "$@" 2>"$t/said"; }
opened() { cat "$t/tray/opened" 2>/dev/null; }

# A process that runs the program named, stopped, as an app that has hung.
hung() {
  cp "$(command -v bash)" "$t/$1"
  # shellcheck disable=SC2016 # the copy's own $$
  "$t/$1" -c 'kill -STOP $$' &
  pids+=($!)
  for _ in $(seq 50); do [[ $(readlink "/proc/$!/exe") == "$t/$1"* ]] && break; sleep 0.1; done
}

tray <<'ITEMS'
org.kde.StatusNotifierItem-4100-1 nm-applet
:1.88 wine-0x200d4-0
ITEMS
if menu wine-0x200d4-0 && [[ $(opened) == ":1.88 /StatusNotifierItem 3280 3400" ]]; then
  pass "a Wine app's menu opens at the pointer on a turned, scaled monitor"
else
  fail "a Wine app's menu opens at the pointer on a turned, scaled monitor: $(opened) $(cat "$t/said")"
fi

tray <<'ITEMS'
:1.88 wine-0x200d4-0
ITEMS
if NO_XRANDR=1 menu wine-0x200d4-0 && [[ $(opened) == ":1.88 /StatusNotifierItem 0 0" ]]; then
  pass "a monitor Xwayland doesn't list leaves the menu at the X screen's corner"
else
  fail "a monitor Xwayland doesn't list leaves the menu at the X screen's corner: $(opened)"
fi
tray <<'ITEMS'
:1.88 wine-0x200d4-0
ITEMS
if NO_HYPRLAND=1 menu wine-0x200d4-0 && [[ $(opened) == ":1.88 /StatusNotifierItem 0 0" ]]; then
  pass "without Hyprland's answer the menu still opens"
else
  fail "without Hyprland's answer the menu still opens: $(opened)"
fi

tray <<'ITEMS'
:1.50/org/ayatana/NotificationItem/steam steam
ITEMS
if menu steam && [[ $(opened) == ":1.50 /org/ayatana/NotificationItem/steam 3280 3400" ]]; then
  pass "an item at a path of its own is found"
else
  fail "an item at a path of its own is found: $(opened)"
fi

tray <<'ITEMS'
:1.88 wine-0x200d4-0
:1.93 wine-0x200d4-0
ITEMS
menu wine-0x200d4-0
if (( $? == 1 )) && [[ -z $(opened) ]] && grep -q '2 tray items' "$t/said"; then
  pass "nothing opens when two apps have the Id"
else
  fail "nothing opens when two apps have the Id: $(opened)"
fi

hung someapp
tray <<ITEMS
:1.88 wine-0x200d4-0
:1.70 - ${pids[-1]}
ITEMS
if menu wine-0x200d4-0 && [[ $(opened) == ":1.88 /StatusNotifierItem 3280 3400" ]]; then
  pass "an app that doesn't answer and isn't Wine's holds nothing up"
else
  fail "an app that doesn't answer and isn't Wine's holds nothing up: $(opened) $(cat "$t/said")"
fi

# An update replaces Wine while the app runs: its program then reads "(deleted)".
hung wine-preloader
rm "$t/wine-preloader"
tray <<ITEMS
:1.88 wine-0x200d4-0
:1.71 - ${pids[-1]}
ITEMS
menu wine-0x200d4-0
if (( $? == 1 )) && [[ -z $(opened) ]] && grep -q '1 that may be Wine' "$t/said"; then
  pass "nothing opens while an app running Wine's loader doesn't answer"
else
  fail "nothing opens while an app running Wine's loader doesn't answer: $(opened) $(cat "$t/said")"
fi
# The same hung app is no obstacle to a native app's menu: it can't share its Id.
tray <<ITEMS
:1.50 steam
:1.71 - ${pids[-1]}
ITEMS
if menu steam && [[ $(opened) == ":1.50 /StatusNotifierItem 3280 3400" ]]; then
  pass "a hung Wine app doesn't hold up another app's menu"
else
  fail "a hung Wine app doesn't hold up another app's menu: $(opened)"
fi

tray <<'ITEMS'
:1.50 steam
ITEMS
menu wine-0x200d4-0
if (( $? == 1 )) && [[ -z $(opened) ]]; then pass "nothing opens for an Id no item has"; else fail "nothing opens for an Id no item has: $(opened)"; fi

tray </dev/null
menu wine-0x200d4-0
if (( $? == 1 )) && [[ -z $(opened) ]]; then pass "nothing opens with no tray running"; else fail "nothing opens with no tray running"; fi

menu
first=$?
menu a b
if (( first == 2 && $? == 2 )) && grep -q '^Usage: ' "$t/said"; then pass "a wrong call says how it is called"; else fail "a wrong call says how it is called"; fi

if (( fails > 0 )); then
  echo "tray-context-menu: $fails failed"
  exit 1
fi
echo "tray-context-menu ok"
