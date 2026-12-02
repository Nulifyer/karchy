#!/bin/bash
# Settings › Displays' command, karchy-settings-displays (D-236): the main
# display and the arrangement, on the two monitors of tools/shell-render's
# stand-in compositor (a 34" above a 38"). What `set … main`, `arrange` and
# `forget` save, what they refuse, what `status` reports and the Hyprland
# file they write.
# Usage: tests/settings-displays.sh
#
# Changes nothing on the machine: a made-up home and the stand-in hyprctl.
set -u
root=$(cd "$(dirname "$0")/.." && pwd)
command -v jq >/dev/null || { echo "settings-displays: jq is needed"; exit 2; }

sandbox=$(mktemp -d)
trap 'rm -rf "$sandbox"' EXIT
mkdir -p "$sandbox/bin" "$sandbox/home"
cp "$root/tools/shell-render.d/displays/hyprctl" "$sandbox/bin/hyprctl"
chmod +x "$sandbox/bin/hyprctl"
export HOME=$sandbox/home XDG_CONFIG_HOME=$sandbox/home/.config XDG_STATE_HOME=$sandbox/home/.local/state
export PATH=$sandbox/bin:$PATH
displays=$root/bin/karchy-settings-displays
json=$XDG_CONFIG_HOME/karchy/displays.json
lua_file=$XDG_STATE_HOME/karchy/hypr/displays.lua
small="LG Electronics LG HDR WQHD 0x000691FD"
large="LG Electronics 38GL950G #ASPjok0DoVjd"

failed=0
check() { # check <what> <command>...
  local what=$1
  shift
  if "$@" >/dev/null 2>&1; then return; fi
  echo "FAIL: $what"
  failed=1
}

# Nothing chosen: no main display saved, and each monitor's block from the
# workspaces' state file.
mkdir -p "$XDG_STATE_HOME/karchy"
printf '0\tDP-1\t%s\n1\tDP-3\t%s\n' "$small" "$large" >"$XDG_STATE_HOME/karchy/monitor-workspaces"
status=$("$displays" status)
check "status names no main display" jq -e '.main == null and ([.monitors[].main] == [false, false])' <<<"$status"
check "status has each monitor's block" jq -e '[.monitors[].block] == [0, 1]' <<<"$status"
check "status has make and model" jq -e '.monitors[1].make == "LG Electronics" and .monitors[1].model == "38GL950G"' <<<"$status"

# The 38" chosen: saved under its key, written for Hyprland after the rules.
status=$("$displays" set DP-3 main true)
check "set main saves the key" jq -e --arg k "$large" '.main == $k' "$json"
check "status marks the main display" jq -e '[.monitors[] | select(.main) | .name] == ["DP-3"]' <<<"$status"
check "the Hyprland file names the main display" grep -qxF "if o and o.workspaces then o.workspaces.set_main(\"$large\") end" "$lua_file"
check "choosing the main display writes no monitor rule" bash -c "! grep -q 'hl.monitor' '$lua_file'"
check "main takes only true or false" bash -c "! '$displays' set DP-3 main yes"

# Another chosen: the choice moves.
"$displays" set DP-1 main true >/dev/null
check "a second choice replaces the first" jq -e --arg k "$small" '.main == $k' "$json"
"$displays" set DP-3 main false >/dev/null
check "turning off another's main changes nothing" jq -e --arg k "$small" '.main == $k' "$json"
"$displays" set DP-1 main false >/dev/null
check "turning off the main display drops the choice" jq -e '.main == null' "$json"

# The arrangement: every position in one change.
status=$("$displays" arrange DP-1=200x0 DP-3=0x1440)
check "arrange saves each position" jq -e --arg s "$small" --arg l "$large" '.monitors[$s].position == "200x0" and .monitors[$l].position == "0x1440"' "$json"
check "arrange's status shows the new places" jq -e '[.monitors[] | [.x, .y]] == [[200, 0], [0, 1440]]' <<<"$status"
check "the Hyprland file has the positions" grep -qF 'position = "200x0"' "$lua_file"
check "arrange refuses a position that isn't XxY" bash -c "! '$displays' arrange DP-1=left"
check "arrange refuses a monitor it doesn't know" bash -c "! '$displays' arrange HDMI-9=0x0"
check "arrange refuses nothing to arrange" bash -c "! '$displays' arrange"
check "a refused arrange changes nothing" jq -e --arg s "$small" '.monitors[$s].position == "200x0"' "$json"

# Color modes, Hyprland's presets.
for mode in auto srgb edid dcip3 dp3 adobe wide hdr hdredid; do
  check "color mode $mode" "$displays" set DP-3 cm "$mode"
done
check "an unknown color mode is refused" bash -c "! '$displays' set DP-3 cm p3"

# Back to automatic forgets the main display with the rest.
"$displays" set DP-3 main true >/dev/null
"$displays" forget DP-3 >/dev/null
check "forget drops the monitor's settings" jq -e --arg l "$large" '.monitors[$l] == null' "$json"
check "forget drops it as the main display" jq -e '.main == null' "$json"
check "forget keeps the other monitor's" jq -e --arg s "$small" '.monitors[$s].position == "200x0"' "$json"

if ((failed)); then exit 1; fi
echo "settings-displays: ok"
