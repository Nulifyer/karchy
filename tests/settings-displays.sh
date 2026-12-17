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

# Off is written as off, and on again as on.
"$displays" set DP-1 enabled false >/dev/null
check "off is written as off" bash -c "grep -F 'desc:$small' '$lua_file' | grep -qF 'disabled = true'"
check "turning the last display off is refused" bash -c "! '$displays' set DP-3 enabled false"
"$displays" set DP-1 enabled true >/dev/null
check "on is written as on" bash -c "! grep -q 'disabled' '$lua_file'"

# Variable refresh: karchy's default is off (default/hypr/looknfeel.lua's
# misc.vrr), and a display has it only by its own choice here, which is
# written on that display's rule, where Hyprland reads it before the default.
check "a display without a choice has no variable refresh on its rule" bash -c "grep -q 'hl.monitor' '$lua_file' && ! grep -q 'vrr' '$lua_file'"
"$displays" set DP-3 vrr 2 >/dev/null
check "a display's variable refresh is saved for it alone" jq -e --arg s "$small" --arg l "$large" '.monitors[$l].vrr == 2 and (.monitors[$s] | has("vrr") | not)' "$json"
check "and written on its own rule" test "$(grep -c 'vrr = 2' "$lua_file")" = 1
check "on the rule of that display" bash -c "grep -F 'vrr = 2' '$lua_file' | grep -qF 'desc:$large'"
"$displays" set DP-3 vrr 0 >/dev/null
check "off, once chosen, is written too" bash -c "grep -F 'vrr = 0' '$lua_file' | grep -qF 'desc:$large'"
check "variable refresh takes 0, 1 or 2" bash -c "! '$displays' set DP-3 vrr 3"
check "the Settings window's files load after karchy's look, so the choice is read last" bash -c "
  look=\$(grep -n 'require(\"default.hypr.looknfeel\")' '$root/karchy/hypr/init.lua' | cut -d: -f1)
  files=\$(grep -n '\"displays\", \"input\", \"power\", \"accessibility\"' '$root/karchy/hypr/init.lua' | cut -d: -f1)
  [[ -n \$look && -n \$files ]] && ((look < files))"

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

# Two monitors that describe themselves alike (QEMU's two heads, no serial):
# each keyed with its port, its rule naming the port, not `desc:`, which
# would match both.
rm -f "$json"
export RENDER_DISPLAYS=twins
qemu="Red Hat Inc. QEMU Monitor"
status=$("$displays" status)
check "twins are keyed by their port" jq -e --arg q "$qemu" '[.monitors[].key] == ["\($q) (Virtual-1)", "\($q) (Virtual-2)"]' <<<"$status"
"$displays" arrange Virtual-1=1280x0 Virtual-2=0x0 >/dev/null
check "each twin keeps its own position" jq -e --arg q "$qemu" \
  '.monitors["\($q) (Virtual-1)"].position == "1280x0" and .monitors["\($q) (Virtual-2)"].position == "0x0"' "$json"
check "a twin's rule names its port" grep -qF 'hl.monitor({ output = "Virtual-2", mode = "preferred", position = "0x0"' "$lua_file"
check "a twin's rule is for the monitor with its description on that port" \
  grep -qF "if not (o and o.workspaces) or o.workspaces.port_rule(\"Virtual-2\", \"$qemu\") then hl.monitor({ output = \"Virtual-2\"" "$lua_file"
check "no twin's rule matches by description" bash -c "! grep -q 'desc:' '$lua_file'"
status=$("$displays" status)
check "status shows the twins where they were put" jq -e '[.monitors[] | [.name, .x]] == [["Virtual-1", 1280], ["Virtual-2", 0]]' <<<"$status"
"$displays" set Virtual-2 main true >/dev/null
check "the main twin is named with its port" grep -qxF "if o and o.workspaces then o.workspaces.set_main(\"$qemu (Virtual-2)\", \"Virtual-2\") end" "$lua_file"
check "status marks only that twin main" jq -e '[.monitors[] | select(.main) | .name] == ["Virtual-2"]' <<<"$("$displays" status)"
"$displays" set Virtual-2 main false >/dev/null
check "the main twin's port goes with the choice" jq -e '.main == null and .mainOutput == null' "$json"

# One twin unplugged: the one left is keyed by its description alone, and
# the twins' port rules and main stay out of the file, where they would
# override its settings.
"$displays" set Virtual-1 main true >/dev/null
export RENDER_DISPLAYS=twin-alone
status=$("$displays" status)
check "the twin left is keyed by its description" jq -e --arg q "$qemu" '[.monitors[].key] == [$q]' <<<"$status"
"$displays" set Virtual-1 position 0x0 >/dev/null
check "the twin left gets a rule by its description" grep -qF "hl.monitor({ output = \"desc:$qemu\", mode = \"preferred\", position = \"0x0\"" "$lua_file"
check "no port rule is left for the twins" bash -c "! grep -q 'output = \"Virtual-' '$lua_file'"
check "the twins keep their settings for when they are back" jq -e --arg q "$qemu" \
  '.monitors["\($q) (Virtual-1)"].position == "1280x0" and .monitors["\($q) (Virtual-2)"].position == "0x0"' "$json"
check "no saved port is left beside them" jq -e '[.monitors[].output] | all(. == null)' "$json"
check "the main twin's port is left out while it isn't plugged in" jq -e '.mainOutput == null' "$json"
check "and no main is handed over by port" bash -c "! grep -q 'Virtual-1\") end' '$lua_file'"

# Both back: their port rules return; the settings saved under the bare
# description while both were plugged in (before twins were told apart)
# would put both on one place, so they get no rule while both are here.
export RENDER_DISPLAYS=twins
"$displays" set Virtual-1 transform 0 >/dev/null
check "the twins' port rules are back" grep -qF 'port_rule("Virtual-1"' "$lua_file"
check "the main twin is handed over by its port again" grep -qxF "if o and o.workspaces then o.workspaces.set_main(\"$qemu (Virtual-1)\", \"Virtual-1\") end" "$lua_file"
check "the bare description's settings have no rule while both twins are here" bash -c "! grep -q 'desc:' '$lua_file'"
check "and are kept" jq -e --arg q "$qemu" '.monitors[$q].position == "0x0"' "$json"
unset RENDER_DISPLAYS

if ((failed)); then exit 1; fi
echo "settings-displays: ok"
