#!/bin/bash
# Settings › Input's command, karchy-settings-input, and the touchpad's
# scrolling speed it sets (D-216): what `set` takes and refuses, what it
# writes for Hyprland, and that default/hypr/input.lua, with that file loaded
# after it as karchy/hypr/init.lua does, scales the touchpad's factor and the
# terminals' own scroll_touchpad rules together.
# Usage: tests/settings-input.sh
#
# Changes nothing on the machine: a made-up home, a hyprctl with no
# options to report, and Hyprland's `hl` as a Lua table that records what it is given.
set -u
root=$(cd "$(dirname "$0")/.." && pwd)
for needed in jq lua; do
  command -v "$needed" >/dev/null || { echo "settings-input: $needed is needed"; exit 2; }
done

sandbox=$(mktemp -d)
trap 'rm -rf "$sandbox"' EXIT
mkdir -p "$sandbox/bin" "$sandbox/home"
printf '#!/bin/bash\necho "{}"\n' >"$sandbox/bin/hyprctl"
chmod +x "$sandbox/bin/hyprctl"

export HOME=$sandbox/home XDG_CONFIG_HOME=$sandbox/home/.config XDG_STATE_HOME=$sandbox/home/.local/state
export PATH=$sandbox/bin:$PATH
input=$root/bin/karchy-settings-input
json=$XDG_CONFIG_HOME/karchy/input.json
lua_file=$XDG_STATE_HOME/karchy/hypr/input.lua

failed=0
check() { # check <what> <command>...
  local what=$1
  shift
  if "$@" >/dev/null 2>&1; then return; fi
  echo "FAIL: $what"
  failed=1
}
refused() { ! "$input" set "$1" "$2" >/dev/null 2>&1; }

# The factors Hyprland would hold after its config has loaded: karchy's
# defaults, then the generated file if there is one. Prints
# "<touchpad factor> <kitty's rule> <foot's> <ghostty's>".
factors() {
  KARCHY_PATH=$root GENERATED=$lua_file lua - <<'LUA'
local repo = os.getenv("KARCHY_PATH")
package.path = repo .. "/?.lua;" .. package.path
local config, rules = {}, {}
local function merge(into, from)
  for key, value in pairs(from) do
    if type(value) == "table" then
      into[key] = type(into[key]) == "table" and into[key] or {}
      merge(into[key], value)
    else
      into[key] = value
    end
  end
end
hl = {
  config = function(values) merge(config, values) end,
  window_rule = function(rule) table.insert(rules, rule) end,
}
o = {
  window = function(match, rule)
    rule.match = type(match) == "string" and { class = match } or match
    hl.window_rule(rule)
  end,
}
dofile(repo .. "/default/hypr/input.lua")
local generated = io.open(os.getenv("GENERATED"), "r")
if generated then
  generated:close()
  dofile(os.getenv("GENERATED"))
end
-- A later rule wins over an earlier one for the same window.
local function rule_for(class)
  local factor
  for _, rule in ipairs(rules) do
    if rule.match.class == class and rule.scroll_touchpad then factor = rule.scroll_touchpad end
  end
  return factor
end
print(string.format("%.3f %.3f %.3f %.3f", config.input.touchpad.scroll_factor,
  rule_for("(Alacritty|kitty)"), rule_for("foot"), rule_for("com.mitchellh.ghostty")))
LUA
}

check "karchy's own speed is 0.4, the terminals 1.5, 2 and 0.2" \
  test "$(factors)" = "0.400 1.500 2.000 0.200"

check "set touchpadScrollFactor 0.8 is taken" "$input" set touchpadScrollFactor 0.8
check "it is saved in input.json" jq -e '.settings.touchpadScrollFactor == 0.8' "$json"
check "it is written as karchy's function, not as a bare option" grep -qx 'o.touchpad_scroll(0.8)' "$lua_file"
check "no bare scroll_factor is written" bash -c "! grep -q scroll_factor '$lua_file'"
check "twice the speed doubles the terminals' rules too" \
  test "$(factors)" = "0.800 3.000 4.000 0.400"

check "another setting beside it keeps both" "$input" set tapToClick false
check "the touchpad block and the function are both written" \
  bash -c "grep -q 'tap_to_click = false' '$lua_file' && grep -qx 'o.touchpad_scroll(0.8)' '$lua_file'"
check "the file still loads" test "$(factors)" = "0.800 3.000 4.000 0.400"

check "the ends of the range are taken" bash -c "'$input' set touchpadScrollFactor 0.1 && '$input' set touchpadScrollFactor 1.5"
check "a quarter of the speed" test "$("$input" set touchpadScrollFactor 0.1 >/dev/null; factors)" = "0.100 0.375 0.500 0.050"
for bad in 0 0.05 1.55 2 -0.4 fast "" 0.4x .4 1e0; do
  check "set touchpadScrollFactor '$bad' is refused" refused touchpadScrollFactor "$bad"
done
check "a refused value changes nothing" jq -e '.settings.touchpadScrollFactor == 0.1' "$json"

check "reset touchpadScrollFactor" "$input" reset touchpadScrollFactor
check "reset drops the function's line" bash -c "! grep -q touchpad_scroll '$lua_file'"
check "and karchy's speed is back" test "$(factors)" = "0.400 1.500 2.000 0.200"
check "status names the setting" bash -c "'$input' status | jq -e '.values | has(\"touchpadScrollFactor\")'"

((failed)) && exit 1
echo "settings-input: ok"
