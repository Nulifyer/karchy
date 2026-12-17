#!/bin/bash
# Settings › Accessibility's command, karchy-settings-accessibility, and the
# Hyprland module it writes for, default/hypr/accessibility.lua (D-341): what
# `set` takes and refuses and what it saves; that the generated file, loaded
# after the module as karchy/hypr/init.lua does, gives Hyprland the
# animations, the pointer's size and the magnifier's level and step; how the
# magnifier's keys zoom, and that a reload keeps the zoom; that a contrast
# theme and solid windows give back what was there before them.
# Usage: tests/settings-accessibility.sh
#
# Changes nothing on the machine: a made-up home, a hyprctl that answers from
# a file and writes down what it is asked, a theme command and a transparency
# command that keep their state in the sandbox, and Hyprland's `hl` as a Lua
# table that records what it is given.
set -u
root=$(cd "$(dirname "$0")/.." && pwd)
for needed in jq lua; do
  command -v "$needed" >/dev/null || { echo "settings-accessibility: $needed is needed"; exit 2; }
done

sandbox=$(mktemp -d)
trap 'rm -rf "$sandbox"' EXIT
mkdir -p "$sandbox/bin" "$sandbox/home/.local/state/karchy/current" "$sandbox/run"
export HOME=$sandbox/home XDG_CONFIG_HOME=$sandbox/home/.config XDG_STATE_HOME=$sandbox/home/.local/state
export XDG_RUNTIME_DIR=$sandbox/run SANDBOX=$sandbox
export PATH=$sandbox/bin:$PATH

# hyprctl: getoption answers from $SANDBOX/options (lines "<option> <json>"),
# everything else is written to $SANDBOX/hyprctl.log.
cat >"$sandbox/bin/hyprctl" <<'HYPRCTL'
#!/bin/bash
[[ ${1:-} == -j ]] && shift
if [[ ${1:-} == getoption ]]; then
  answer=$(sed -n "s|^$2 ||p" "$SANDBOX/options" 2>/dev/null)
  echo "${answer:-{\}}"
  exit 0
fi
printf '%s\n' "$*" >>"$SANDBOX/hyprctl.log"
HYPRCTL
cat >"$sandbox/bin/karchy-theme-set" <<'THEME'
#!/bin/bash
[[ $1 == missing ]] && { echo "Theme 'missing' does not exist"; exit 1; }
echo "$1" >"$HOME/.local/state/karchy/current/theme.name"
echo "$1" >>"$SANDBOX/themes.log"
THEME
cat >"$sandbox/bin/karchy-hyprland-window-transparency" <<'TRANSPARENCY'
#!/bin/bash
file=$SANDBOX/transparency
if (($# == 0)); then cat "$file" 2>/dev/null || echo transparent; exit 0; fi
echo "$1" >"$file"
TRANSPARENCY
chmod +x "$sandbox"/bin/*

a11y=$root/bin/karchy-settings-accessibility
json=$XDG_CONFIG_HOME/karchy/accessibility.json
lua_file=$XDG_STATE_HOME/karchy/hypr/accessibility.lua
theme_name=$HOME/.local/state/karchy/current/theme.name

failed=0
check() { # check <what> <command>...
  local what=$1
  shift
  if "$@" >/dev/null 2>&1; then return; fi
  echo "FAIL: $what"
  failed=1
}
refused() { ! "$a11y" "$@" >/dev/null 2>&1; }
value() { "$a11y" status | jq -r ".values.$1"; }
asked() { grep -cFx -- "$1" "$sandbox/hyprctl.log" 2>/dev/null || true; }

# ---- what the command takes, saves and writes

check "status without a file: karchy's defaults" bash -c "'$a11y' status | jq -e '.values == {animations: true, transparency: true, pointerSize: 24, zoomLevel: 200, zoomIncrement: 100, contrast: \"none\", magnifier: false, zoom: 100} and .saved == {}'"
check "status writes nothing" test ! -e "$json"

check "set pointerSize 48 is taken" "$a11y" set pointerSize 48
check "it is saved" jq -e '.version == 1 and .settings == {pointerSize: 48}' "$json"
check "it is written as karchy's function" grep -qx 'o.pointer_size(48)' "$lua_file"
check "Hyprland is reloaded for it" test "$(asked reload)" = 1
check "the ends of the range are taken" bash -c "'$a11y' set pointerSize 16 && '$a11y' set pointerSize 256"
for bad in 15 257 0 -24 big "" 24.5 0x30 "48; os.exit()"; do
  check "set pointerSize '$bad' is refused" refused set pointerSize "$bad"
done
check "a refused value changes nothing" jq -e '.settings.pointerSize == 256' "$json"

check "set animations false is taken" "$a11y" set animations false
check "it is Hyprland's animations.enabled" grep -qx 'hl.config({ animations = { enabled = false } })' "$lua_file"
check "the pointer's line stays beside it" grep -qx 'o.pointer_size(256)' "$lua_file"
check "status says off without a session" test "$(value animations)" = false
echo 'animations:enabled {"bool": true}' >"$sandbox/options"
check "Hyprland's own word wins in status (a line of the person's own)" test "$(value animations)" = true
rm -f "$sandbox/options"
check "set animations true is taken" "$a11y" set animations true
check "on is karchy's default: nothing is saved for it" jq -e '.settings | has("animations") | not' "$json"
check "and no line is written for it" bash -c "! grep -q animations '$lua_file'"
for bad in yes 1 "" on; do
  check "set animations '$bad' is refused" refused set animations "$bad"
done

# A session drawn on the processor, as karchy-hw-renderer marks it: off is
# karchy's default there (default/hypr/software-rendering.lua), so on is the
# person's choice and is saved.
export HYPRLAND_INSTANCE_SIGNATURE=drawn-on-the-processor
mkdir -p "$XDG_RUNTIME_DIR/hypr/$HYPRLAND_INSTANCE_SIGNATURE"
: >"$XDG_RUNTIME_DIR/hypr/$HYPRLAND_INSTANCE_SIGNATURE/karchy-software-rendering"
echo 'animations:enabled {"bool": false}' >"$sandbox/options"
check "drawn on the processor: status says off, with nothing saved" test "$(value animations)" = false
rm -f "$sandbox/options"
check "drawn on the processor: set animations true is taken" "$a11y" set animations true
check "there on is saved" jq -e '.settings.animations == true' "$json"
check "and written, to win over karchy's default for the session" grep -qx 'hl.config({ animations = { enabled = true } })' "$lua_file"
check "set animations false is saved as ever" bash -c "'$a11y' set animations false >/dev/null && jq -e '.settings.animations == false' '$json' && grep -qx 'hl.config({ animations = { enabled = false } })' '$lua_file'"
"$a11y" set animations true >/dev/null
check "reset animations goes back to karchy's default" bash -c "'$a11y' reset animations >/dev/null && jq -e '.settings | has(\"animations\") | not' '$json' && ! grep -q animations '$lua_file'"
"$a11y" set animations true >/dev/null
rm "$XDG_RUNTIME_DIR/hypr/$HYPRLAND_INSTANCE_SIGNATURE/karchy-software-rendering"
check "a saved on holds in a session drawn on the graphics card" grep -qx 'hl.config({ animations = { enabled = true } })' "$lua_file"
check "where turning them on again saves nothing" bash -c "'$a11y' set animations true >/dev/null && jq -e '.settings | has(\"animations\") | not' '$json' && ! grep -q animations '$lua_file'"
unset HYPRLAND_INSTANCE_SIGNATURE

before=$(asked reload)
check "set zoomLevel 250 is taken" "$a11y" set zoomLevel 250
check "set zoomIncrement 50 is taken" "$a11y" set zoomIncrement 50
check "both are one call of karchy's function, as factors" grep -qx 'o.magnifier_settings({ level = 2.5, step = 0.5 })' "$lua_file"
check "the magnifier's Lua is told at once" test "$(asked 'eval o.magnifier_settings({ level = 2.5, step = 0.5 })')" = 1
check "without a reload, so a zoomed screen stays zoomed" test "$(asked reload)" = "$before"
check "an off magnifier is not zoomed by a new level" test "$(grep -c 'o.magnifier("set"' "$sandbox/hyprctl.log")" = 0
echo 'cursor:zoom_factor {"float": 3.000000}' >"$sandbox/options"
check "status reads the zoom from Hyprland" bash -c "'$a11y' status | jq -e '.values.magnifier == true and .values.zoom == 300'"
check "a magnifier that is on goes to the new level" bash -c "'$a11y' set zoomLevel 400 >/dev/null && grep -qFx 'eval o.magnifier(\"set\", 4)' '$sandbox/hyprctl.log'"
rm -f "$sandbox/options"
echo 1.5 >"$XDG_RUNTIME_DIR/karchy-magnifier"
check "without Hyprland's answer, the zoom its Lua published" test "$(value zoom)" = 150
rm -f "$XDG_RUNTIME_DIR/karchy-magnifier"
for bad in 100 104 1001 2.5 big ""; do
  check "set zoomLevel '$bad' is refused" refused set zoomLevel "$bad"
done
for bad in 0 30 500 -5 ""; do
  check "set zoomIncrement '$bad' is refused" refused set zoomIncrement "$bad"
done
for good in 5 10 25 50 100 150 200 400; do
  check "set zoomIncrement $good is taken" "$a11y" set zoomIncrement "$good"
done

check "the magnifier's verbs reach its Lua" bash -c "'$a11y' magnifier in >/dev/null && '$a11y' magnifier out >/dev/null && '$a11y' magnifier off >/dev/null && '$a11y' magnifier toggle >/dev/null && '$a11y' magnifier on >/dev/null"
check "each as the key's own call" test "$(grep -c '^eval o.magnifier("\(in\|out\|off\|toggle\|on\)")$' "$sandbox/hyprctl.log")" = 5
check "another verb is refused" refused magnifier zoom
check "a verb is not Lua of the caller's" refused magnifier 'in") os.exit('

check "an unknown setting is refused" refused set textSize 14
check "extra words are refused" refused set pointerSize 48 now
check "reset pointerSize" "$a11y" reset pointerSize
check "drops its line" bash -c "! grep -q pointer_size '$lua_file'"
check "and karchy's size is back" test "$(value pointerSize)" = 24
check "reset of what is not saved here is refused" refused reset contrast
check "reset all" "$a11y" reset all
check "forgets every choice" jq -e '.settings == {}' "$json"
check "and leaves only the file's two comment lines" test "$(grep -vc '^--' "$lua_file")" = 0
printf '{"version": 2, "settings": {"pointerSize": 96}}\n' >"$json"
check "a file of another version reads as no choices" test "$(value pointerSize)" = 24
printf 'not json\n' >"$json"
check "a broken file reads as no choices" test "$(value pointerSize)" = 24
rm -f "$json"

# ---- contrast themes

echo gruvbox >"$theme_name"
check "contrast is none on an ordinary theme" test "$(value contrast)" = none
check "set contrast dark is taken" "$a11y" set contrast dark
check "it applies the High Contrast theme" test "$(cat "$theme_name")" = high-contrast
check "status says dark" test "$(value contrast)" = dark
check "dark to light is one more theme change" "$a11y" set contrast light
check "to High Contrast Light" test "$(cat "$theme_name")" = high-contrast-light
check "None brings back the theme from before both" bash -c "'$a11y' set contrast none >/dev/null && test \"\$(cat '$theme_name')\" = gruvbox"
check "None again changes no theme" bash -c "n=\$(wc -l <'$sandbox/themes.log'); '$a11y' set contrast none >/dev/null && test \"\$(wc -l <'$sandbox/themes.log')\" = \"\$n\""
"$a11y" set contrast dark >/dev/null
echo nord >"$theme_name"
check "another theme chosen in Appearance ends it" test "$(value contrast)" = none
"$a11y" set contrast light >/dev/null
check "and is the one that comes back" bash -c "'$a11y' set contrast none >/dev/null && test \"\$(cat '$theme_name')\" = nord"
echo high-contrast >"$theme_name"
check "with no theme remembered, None gives karchy's default" bash -c "'$a11y' set contrast none >/dev/null && test \"\$(cat '$theme_name')\" = nulifyer"
echo missing >"$theme_name"
"$a11y" set contrast dark >/dev/null
check "a remembered theme that is gone gives karchy's default too" bash -c "'$a11y' set contrast none >/dev/null && test \"\$(cat '$theme_name')\" = nulifyer"
check "another contrast is refused" refused set contrast aquatic
check "the bundled themes are the ones it names" test -f "$root/themes/high-contrast/colors.toml" -a -f "$root/themes/high-contrast-light/colors.toml"
check "it saves nothing in accessibility.json" test ! -e "$json"

# ---- transparency

check "see-through windows read as on" test "$(value transparency)" = true
check "set transparency false makes them solid" bash -c "'$a11y' set transparency false >/dev/null && test \"\$(cat '$sandbox/transparency')\" = opaque"
check "status says off" test "$(value transparency)" = false
check "on brings transparent back" bash -c "'$a11y' set transparency true >/dev/null && test \"\$(cat '$sandbox/transparency')\" = transparent"
echo glassy >"$sandbox/transparency"
"$a11y" set transparency false >/dev/null
check "glassy windows come back glassy" bash -c "'$a11y' set transparency true >/dev/null && test \"\$(cat '$sandbox/transparency')\" = glassy"
check "on while on keeps glassy" bash -c "'$a11y' set transparency true >/dev/null && test \"\$(cat '$sandbox/transparency')\" = glassy"

# ---- the Hyprland module

# Loads default/hypr/accessibility.lua and then the generated file, as
# Hyprland does on every load of its config, and runs the script given: `reload`
# loads it again (the config's own options are back, the handlers are new, then
# config.reloaded fires), `fresh` does it with a new Lua state's globals, as a
# Hyprland that starts its Lua again.
module() {
  KARCHY_PATH=$root GENERATED=$lua_file SCRIPT=$1 lua - <<'LUA'
local repo = os.getenv("KARCHY_PATH")
package.path = repo .. "/?.lua;" .. package.path
local generated_file, script = os.getenv("GENERATED"), os.getenv("SCRIPT")
-- Hyprland's environment, which hl.env changes.
local environment = { HYPRLAND_INSTANCE_SIGNATURE = "session-1", XCURSOR_THEME = "Adwaita", XDG_RUNTIME_DIR = os.getenv("XDG_RUNTIME_DIR") }
os.getenv = function(name) return environment[name] end
local zoom, handlers, ran = 1, {}, {}
hl = {
  env = function(name, value) environment[name] = value end,
  config = function(values) if values.cursor and values.cursor.zoom_factor then zoom = values.cursor.zoom_factor end end,
  get_config = function() return false end,
  on = function(event, fn) handlers[event] = handlers[event] or {}; table.insert(handlers[event], fn) end,
  exec_cmd = function(command) table.insert(ran, command) end,
}
o = { bind_expressions = {}, shell_quote = function(text) return "'" .. text .. "'" end }
local function published()
  local file = io.open(environment.XDG_RUNTIME_DIR .. "/karchy-magnifier", "r")
  local text = file and file:read("l") or "none"
  if file then file:close() end
  return text
end
function reload()
  zoom, handlers = 1, {}
  -- default/hypr/envs.lua
  hl.env("XCURSOR_SIZE", "24")
  hl.env("HYPRCURSOR_SIZE", "24")
  package.loaded["default.hypr.accessibility"] = nil
  require("default.hypr.accessibility")
  local generated = io.open(generated_file, "r")
  if generated then
    generated:close()
    dofile(generated_file)
  end
  for _, fn in ipairs(handlers["config.reloaded"] or {}) do fn() end
end
function fresh()
  karchy_magnifier_zoom, karchy_pointer_size = nil, nil
  reload()
end
function show(...) print(string.format(...)) end
function state() return string.format("%g/%s", zoom, published()) end
function commands() return table.concat(ran, " && ") end
function size() return environment.XCURSOR_SIZE .. "/" .. environment.HYPRCURSOR_SIZE end
function new_session() environment.HYPRLAND_INSTANCE_SIGNATURE = "session-2" end
reload()
dofile(script)
LUA
}
script() { cat >"$sandbox/script.lua"; module "$sandbox/script.lua"; }

check "the first load: the magnifier is off, and says so to the shell" test "$(script <<<'show(state())')" = "1/1"
check "zoom in turns it on at 200%" test "$(script <<<'o.magnifier("in") show(state())')" = "2/2"
check "then a step of 100% each" test "$(script <<<'o.magnifier("in") o.magnifier("in") o.magnifier("in") show(state())')" = "4/4"
check "never past Hyprland's 10" test "$(script <<<'for _ = 1, 12 do o.magnifier("in") end show(state())')" = "10/10"
check "zoom out steps back" test "$(script <<<'o.magnifier("set", 4) o.magnifier("out") show(state())')" = "3/3"
check "and turns it off at 100%" test "$(script <<<'o.magnifier("in") o.magnifier("out") show(state())')" = "1/1"
check "zoom out while off does nothing" test "$(script <<<'o.magnifier("out") show(state())')" = "1/1"
check "off turns it off from any zoom" test "$(script <<<'o.magnifier("set", 7.5) o.magnifier("off") show(state())')" = "1/1"
check "on keeps a zoom that is on" test "$(script <<<'o.magnifier("set", 3) o.magnifier("on") show(state())')" = "3/3"
check "toggle is on at the level, then off" test "$(script <<<'o.magnifier("toggle") io.write(state(), " ") o.magnifier("toggle") show(state())')" = "2/2 1/1"
check "the keys' functions are the same calls" test "$(script <<<'o.magnifier_in() o.magnifier_in() o.magnifier_out() io.write(state(), " ") o.magnifier_off() show(state())')" = "2/2 1/1"
check "each is named for Settings › Keybindings" test "$(script <<<'show("%s %s %s", o.bind_expressions[o.magnifier_in], o.bind_expressions[o.magnifier_out], o.bind_expressions[o.magnifier_off])')" = 'o.magnifier("in") o.magnifier("out") o.magnifier("off")'
check "a reload keeps the zoom" test "$(script <<<'o.magnifier("set", 3) reload() show(state())')" = "3/3"
check "also when Hyprland starts its Lua again" test "$(script <<<'o.magnifier("set", 3) fresh() show(state())')" = "3/3"
check "a new session starts with it off" test "$(script <<<'o.magnifier("set", 3) new_session() fresh() show(state())')" = "1/1"

"$a11y" set zoomLevel 250 >/dev/null
"$a11y" set zoomIncrement 25 >/dev/null
check "the person's level and step, from the generated file" test "$(script <<<'o.magnifier("in") io.write(state(), " ") o.magnifier("in") show(state())')" = "2.5/2.5 2.75/2.75"
check "a step that leaves 100% behind turns it off" test "$(script <<<'o.magnifier("set", 1.2) o.magnifier("out") show(state())')" = "1/1"
"$a11y" reset all >/dev/null

check "karchy's pointer size runs nothing" test "$(script <<<'show("%s [%s]", size(), commands())')" = "24/24 []"
"$a11y" set pointerSize 48 >/dev/null
check "a session that starts with a size takes it from its environment" test "$(script <<<'show("%s [%s]", size(), commands())')" = "48/48 []"
"$a11y" reset pointerSize >/dev/null
cat >"$sandbox/grow.lua" <<LUA
local file = io.open("$lua_file", "w")
file:write("o.pointer_size(72)\n")
file:close()
reload()
show("%s [%s]", size(), commands())
LUA
check "a size chosen in a running session: Hyprland's pointer, then the apps started next" \
  test "$(module "$sandbox/grow.lua")" = "72/72 [hyprctl setcursor 'Adwaita' 72; dbus-update-activation-environment --systemd XCURSOR_SIZE HYPRCURSOR_SIZE]"
# (Each of these starts from a session without a size of the person's.)
: >"$lua_file"
cat >"$sandbox/regrow.lua" <<LUA
local file = io.open("$lua_file", "w")
file:write("o.pointer_size(72)\n")
file:close()
reload() reload() fresh()
show(commands())
LUA
check "once, however often the config loads after it" \
  test "$(module "$sandbox/regrow.lua" | grep -o setcursor | wc -l)" = 1
: >"$lua_file"
cat >"$sandbox/back.lua" <<LUA
local file = io.open("$lua_file", "w")
file:write("o.pointer_size(72)\n")
file:close()
reload()
io.open("$lua_file", "w"):close()
reload()
show("%s [%s]", size(), commands():match(".* && (.*)") or "")
LUA
check "a reset goes back to karchy's 24" \
  test "$(module "$sandbox/back.lua")" = "24/24 [hyprctl setcursor 'Adwaita' 24; dbus-update-activation-environment --systemd XCURSOR_SIZE HYPRCURSOR_SIZE]"
: >"$lua_file"
check "a size out of range in the file is not taken" test "$(script <<<'o.pointer_size(4000) o.pointer_size("big") show(size())')" = "24/24"

((failed)) && exit 1
echo "settings-accessibility: ok"
