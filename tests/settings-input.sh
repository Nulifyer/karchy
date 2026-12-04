#!/bin/bash
# Settings › Input's command, karchy-settings-input, and the touchpad's
# scrolling speed it sets (D-216): what `set` takes and refuses, what it
# writes for Hyprland, and that default/hypr/input.lua, with that file loaded
# after it as karchy/hypr/init.lua does, scales the touchpad's factor and the
# terminals' own scroll_touchpad rules together. The keyboard layouts: what
# `layout add|remove|move` keep and refuse, that the list the command shows
# is the one default/hypr/keyboard.lua hands Hyprland, and the switch key's
# XKB option, and the copy of the layouts the sign-in screen reads.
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
# pkexec runs the root helper as it is; the helper stands in for
# /usr/lib/karchy/account-profile: it writes the sign-in screen's layouts
# file as that one does, and counts its calls.
printf '#!/bin/bash\nexec "$@"\n' >"$sandbox/bin/pkexec"
mkdir -p "$sandbox/sign-in"
cat >"$sandbox/profile" <<'PROFILE'
#!/bin/bash
[[ $1 == layouts ]] || exit 64
shift
echo call >>"$KARCHY_SIGN_IN_DIR/calls"
target=$KARCHY_SIGN_IN_DIR/$(id -un).layouts
if (($# == 0)); then rm -f "$target"; exit 0; fi
layout="" variant=""
for l in "$@"; do
  layout+="${layout:+,}${l%%:*}"
  [[ $l == *:* ]] && variant+=",${l#*:}" || variant+=","
done
variant=${variant#,}
{ echo "XKBLAYOUT=$layout"; [[ ${variant//,/} == "" ]] || echo "XKBVARIANT=$variant"; } >"$target"
PROFILE
chmod +x "$sandbox/bin/hyprctl" "$sandbox/bin/pkexec" "$sandbox/profile"
export KARCHY_ACCOUNT_PROFILE=$sandbox/profile KARCHY_SIGN_IN_DIR=$sandbox/sign-in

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

# ---- the touchpad's own pointer speed

# The device rules Hyprland would hold: karchy's input.lua and the generated
# file loaded while Hyprland knows no devices yet, as at its first start, then
# the session's start with a mouse, a keyboard and two touchpads. Prints
# "<rules before the start>|<name>=<speed> ..." in the devices' order.
device_rules() {
  KARCHY_PATH=$root GENERATED=$lua_file lua - <<'LUA'
local repo = os.getenv("KARCHY_PATH")
package.path = repo .. "/?.lua;" .. package.path
local devices, rules, on_start = {}, {}, {}
hl = {
  config = function() end,
  window_rule = function() end,
  get_devices = function() return devices end,
  device = function(spec) table.insert(rules, spec.name .. "=" .. string.format("%.2f", spec.sensitivity)) end,
  on = function(event, fn) if event == "hyprland.start" then table.insert(on_start, fn) end end,
}
o = { window = function() end }
dofile(repo .. "/default/hypr/input.lua")
local generated = io.open(os.getenv("GENERATED"), "r")
if generated then
  generated:close()
  dofile(os.getenv("GENERATED"))
end
local before = #rules
devices = {
  { name = "logitech-mx-master-3", type = "pointer" },
  { name = "elan0670:00-04f3:3150-touchpad", type = "pointer" },
  { name = "at-translated-set-2-keyboard", type = "keyboard" },
  { name = "apple-inc.-magic-trackpad", type = "pointer" },
}
for _, fn in ipairs(on_start) do fn() end
print(before .. "|" .. table.concat(rules, " "))
LUA
}

check "without a speed of its own no touchpad gets a rule" test "$(device_rules)" = "0|"
check "set touchpadSensitivity -0.3 is taken" "$input" set touchpadSensitivity -0.3
check "it is written as karchy's function" grep -qx 'o.touchpad_speed(-0.3)' "$lua_file"
check "the touchpads get it once the session starts; the mouse keeps the shared speed" \
  test "$(device_rules)" = "0|elan0670:00-04f3:3150-touchpad=-0.30 apple-inc.-magic-trackpad=-0.30"
check "status gives the touchpad's own speed" bash -c "'$input' status | jq -e '.values.touchpadSensitivity == -0.3'"
check "the mouse's speed beside it" "$input" set sensitivity 0.5
check "leaves the touchpad's" bash -c "'$input' status | jq -e '.values.touchpadSensitivity == -0.3 and .saved.sensitivity == 0.5'"
for bad in 2 -1.5 fast ""; do
  check "set touchpadSensitivity '$bad' is refused" refused touchpadSensitivity "$bad"
done
check "reset touchpadSensitivity" "$input" reset touchpadSensitivity
check "drops the function's line" bash -c "! grep -q touchpad_speed '$lua_file'"
check "and the touchpad follows the mouse's speed again" \
  bash -c "'$input' status | jq -e '.saved | has(\"touchpadSensitivity\") | not'"
"$input" reset sensitivity >/dev/null 2>&1

# ---- the mouse wheel's scrolling speed

check "set scrollFactor 2 is taken" "$input" set scrollFactor 2
check "it is Hyprland's input.scroll_factor" grep -q '^    scroll_factor = 2,' "$lua_file"
check "the ends of the range are taken" bash -c "'$input' set scrollFactor 0.25 && '$input' set scrollFactor 3"
for bad in 0 0.2 3.05 4 -1 fast ""; do
  check "set scrollFactor '$bad' is refused" refused scrollFactor "$bad"
done
check "the touchpad's factor beside it" "$input" set touchpadScrollFactor 0.8
check "the wheel's leaves the touchpad's and the terminals' alone" test "$(factors)" = "0.800 3.000 4.000 0.400"
check "status reads Hyprland's 1 when it says nothing" bash -c "'$input' reset scrollFactor >/dev/null && '$input' status | jq -e '.values.scrollFactor == 1'"
"$input" reset touchpadScrollFactor >/dev/null 2>&1

# ---- tap twice and drag, and drag lock

check "set tapAndDrag false is taken" "$input" set tapAndDrag false
check "it is Hyprland's tap_and_drag" grep -q 'tap_and_drag = false' "$lua_file"
check "set dragLock true is taken" "$input" set dragLock true
check "on is libinput's sticky lock, 2" grep -q 'drag_lock = 2' "$lua_file"
check "it is saved as on" jq -e '.settings.dragLock == true' "$json"
check "both in one touchpad block" test "$(grep -c 'touchpad = {' "$lua_file")" = 1
check "set dragLock false writes 0" bash -c "'$input' set dragLock false >/dev/null && grep -q 'drag_lock = 0' '$lua_file'"
for bad in 2 yes ""; do
  check "set dragLock '$bad' is refused" refused dragLock "$bad"
done
check "status names both" bash -c "'$input' status | jq -e '.values | has(\"tapAndDrag\") and has(\"dragLock\")'"
printf '#!/bin/bash\n[[ $* == *drag_lock* ]] && echo "{\\"int\\": 1}" || echo "{}"\n' >"$sandbox/bin/hyprctl"
check "Hyprland's timed lock (1) reads as on" bash -c "'$input' status | jq -e '.values.dragLock == true'"
printf '#!/bin/bash\necho "{}"\n' >"$sandbox/bin/hyprctl"
"$input" reset tapAndDrag >/dev/null 2>&1
"$input" reset dragLock >/dev/null 2>&1

# ---- keyboard layouts

layouts_file=$XDG_CONFIG_HOME/karchy/keyboard-layouts
ids() { "$input" status | jq -r '[.layouts[].id] | join(" ")'; }
layout_refused() { ! "$input" layout "$@" >/dev/null 2>&1; }

# What karchy's input.lua, with the generated file after it, gives Hyprland:
# "<kb_layout>|<kb_variant>|<kb_options>".
xkb() {
  KARCHY_PATH=$root GENERATED=$lua_file CONFIG_HOME=$XDG_CONFIG_HOME lua - <<'LUA'
local repo = os.getenv("KARCHY_PATH")
package.path = repo .. "/?.lua;" .. package.path
package.loaded["default.hypr.paths"] = { config_home = os.getenv("CONFIG_HOME") }
local config = {}
hl = { config = function(values)
  for key, value in pairs(values.input or {}) do config[key] = value end
end, window_rule = function() end }
o = { window = function() end }
dofile(repo .. "/default/hypr/input.lua")
local generated = io.open(os.getenv("GENERATED"), "r")
if generated then
  generated:close()
  dofile(os.getenv("GENERATED"))
end
print(config.kb_layout .. "|" .. config.kb_variant .. "|" .. config.kb_options)
LUA
}
# The command's list as kb_layout and kb_variant.
listed() {
  "$input" status | jq -r '[.layouts[].id | split(":")] | (map(.[0]) | join(",")) + "|" + (map(.[1] // "") | join(","))'
}
agrees() { [[ $(xkb) == "$(listed)|"* ]]; }

"$input" reset all >/dev/null 2>&1
printf 'XKBLAYOUT=us\n' >"$layouts_file"
check "one layout: no switch key" test "$(xkb)" = "us||karchy:shift_caps_compose"
check "add German without dead keys" "$input" layout add de:nodeadkeys
check "it goes at the end" test "$(ids)" = "us de:nodeadkeys"
check "the file keeps the layouts and variants in order" \
  bash -c "grep -qx 'XKBLAYOUT=us,de' '$layouts_file' && grep -qx 'XKBVARIANT=,nodeadkeys' '$layouts_file'"
check "two layouts get karchy's Alt + Shift" test "$(xkb)" = "us,de|,nodeadkeys|karchy:shift_caps_compose,karchy:alt_shift_toggle"
check "add Russian" "$input" layout add ru
check "move Russian above German" "$input" layout move ru up
check "the order is kept" test "$(ids)" = "us ru de:nodeadkeys"
check "Hyprland gets the list the command shows" agrees
check "a layout already there is refused" layout_refused add ru
check "a layout xkeyboard-config doesn't know is refused" layout_refused add xx
check "a malformed name is refused" layout_refused add 'de;rm'
check "Russian can't go first" layout_refused move ru up
check "nor can English go, leaving Russian first" layout_refused remove us
check "a refused change leaves the file" test "$(ids)" = "us ru de:nodeadkeys"
check "moving German up past Russian" "$input" layout move de:nodeadkeys up
check "removing English with German first" "$input" layout remove us
check "German leads" test "$(ids)" = "de:nodeadkeys ru"
check "and Hyprland agrees" agrees
check "the last layout stays" bash -c "'$input' layout remove ru >/dev/null && ! '$input' layout remove de:nodeadkeys >/dev/null 2>&1"

# A hand-written file with a non-Latin layout first: English (US) goes in front,
# taking the variant of the us already listed.
printf 'XKBLAYOUT="ru,us"   # mine\nXKBVARIANT=phonetic,intl\n' >"$layouts_file"
check "a hand-written non-Latin first gets English in front" test "$(ids)" = "us:intl ru:phonetic"
check "as keyboard.lua does" agrees
printf 'XKBLAYOUT=gr\n' >"$layouts_file"
check "a lone Greek gets English in front" test "$(ids)" = "us gr"
check "and the switch key" test "$(xkb)" = "us,gr|,|karchy:shift_caps_compose,karchy:alt_shift_toggle"

check "set switchKey ctrl-shift" "$input" set switchKey ctrl-shift
check "it is Ctrl + Shift" test "$(xkb)" = "us,gr|,|karchy:shift_caps_compose,karchy:ctrl_shift_toggle"
check "with another compose key both are kept" "$input" set compose ralt
check "one kb_options line for both" test "$(grep -c kb_options "$lua_file")" = 1
check "it is Right Alt and Ctrl + Shift" test "$(xkb)" = "us,gr|,|compose:ralt,karchy:ctrl_shift_toggle"
check "set switchKey none" "$input" set switchKey none
check "no switch key" test "$(xkb)" = "us,gr|,|compose:ralt"
check "status says none" bash -c "'$input' status | jq -e '.values.switchKey == \"none\"'"
check "a key not offered is refused" refused switchKey super-space
check "the catalog names German without dead keys" \
  bash -c "'$input' catalog | jq -e 'any(.[]; .id == \"de:nodeadkeys\" and .name == \"German (no dead keys)\" and .short == \"de\")'"
# The sign-in screen's copy (D-291): written with every change, the way the
# desktop loads the list, asked of root only when it differs, and taken away
# with the person's own file.
published=$sandbox/sign-in/$(id -un).layouts
calls() { wc -l <"$sandbox/sign-in/calls" 2>/dev/null || echo 0; }
printf 'XKBLAYOUT=us\n' >"$layouts_file"
check "publish gives the sign-in screen the list" "$input" layout publish
check "one layout as it is" test "$(cat "$published")" = "XKBLAYOUT=us"
check "add German without dead keys, for the sign-in screen too" "$input" layout add de:nodeadkeys
check "the sign-in screen has both, with the variant" \
  test "$(cat "$published")" = $'XKBLAYOUT=us,de\nXKBVARIANT=,nodeadkeys'
before=$(calls)
check "publish again" "$input" layout publish
check "an unchanged list asks root nothing" test "$(calls)" = "$before"
printf 'XKBLAYOUT="ru,us"\nXKBVARIANT=phonetic,intl\n' >"$layouts_file"
check "a hand-written file at the session's start" "$input" layout publish
check "reaches it as the desktop loads it" test "$(cat "$published")" = $'XKBLAYOUT=us,ru\nXKBVARIANT=intl,phonetic'
rm -f "$layouts_file"
check "without a file of the person's" "$input" layout publish
check "the sign-in screen uses the install's again" test ! -e "$published"
before=$(calls)
check "and stays so" "$input" layout publish
check "without asking root" test "$(calls)" = "$before"
printf 'XKBLAYOUT=gr\n' >"$layouts_file"

check "reset all keeps the layouts" bash -c "'$input' reset all >/dev/null && test \"\$('$input' status | jq -r '[.layouts[].id] | join(\" \")')\" = 'us gr'"
check "and the switch key is Alt + Shift again" test "$(xkb)" = "us,gr|,|karchy:shift_caps_compose,karchy:alt_shift_toggle"

# Chinese, Japanese and Korean typing (D-344): the page's Input methods row
# shows with fcitx5's settings window, and a layout change reaches fcitx5.
check "no input methods without fcitx5's settings window" bash -c "'$input' status | jq -e '.inputMethods == false'"
printf '#!/bin/bash\n' >"$sandbox/bin/fcitx5-config-qt"
printf '#!/bin/bash\necho "$*" >>"%s/input-method"\n' "$sandbox" >"$sandbox/bin/karchy-input-method"
chmod +x "$sandbox/bin/fcitx5-config-qt" "$sandbox/bin/karchy-input-method"
check "with it, the row shows" bash -c "'$input' status | jq -e '.inputMethods == true'"
check "a layout change tells fcitx5" bash -c "'$input' layout add de >/dev/null && grep -qx layout '$sandbox/input-method'"

((failed)) && exit 1
echo "settings-input: ok"
