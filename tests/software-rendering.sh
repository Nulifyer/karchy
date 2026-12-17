#!/bin/bash
# A session Hyprland draws on the processor runs without animations, until
# the person turns them on: karchy-hw-renderer's sign-in check against
# stand-ins for eglinfo, hyprctl, the notification commands and the shell,
# and the Hyprland file that follows its mark, default/hypr/software-rendering.lua,
# with Hyprland's `hl` as a Lua table that keeps what it is given.
#
#   - drawn in software: the session is marked and Hyprland reloaded, once,
#     also with the sign-in warning turned off; the warning says the
#     animations are off only where they are, and not by the person's choice
#   - drawn on a graphics card, or outside a Hyprland session: nothing
#   - the file turns the animations off in a marked session only, and loads
#     after the theme and before the Settings window's files, so Settings ›
#     Accessibility › Animation effects turned on wins
#
# Changes nothing on the machine and reaches no running desktop.
# Usage: tests/software-rendering.sh
set -u
root=$(cd "$(dirname "$0")/.." && pwd)
for needed in jq lua; do
  command -v "$needed" >/dev/null || { echo "software-rendering: $needed is needed"; exit 2; }
done

sandbox=$(mktemp -d)
trap 'rm -rf "$sandbox"' EXIT
mkdir -p "$sandbox/bin"
export SANDBOX=$sandbox KARCHY_PATH=$root
export PATH=$sandbox/bin:$root/bin:$PATH LANG=C LC_ALL=C
unset WAYLAND_DISPLAY DISPLAY DBUS_SESSION_BUS_ADDRESS

# eglinfo answers with $SANDBOX/renderer, or fails without one.
cat >"$sandbox/bin/eglinfo" <<'STUB'
#!/bin/bash
[[ -s $SANDBOX/renderer ]] || exit 1
printf 'OpenGL core profile vendor: Mesa\nOpenGL core profile renderer: %s\n' "$(cat "$SANDBOX/renderer")"
STUB
# hyprctl: getoption answers from $HOME/options, the rest is written down.
cat >"$sandbox/bin/hyprctl" <<'STUB'
#!/bin/bash
[[ ${1:-} == -j ]] && shift
if [[ ${1:-} == getoption ]]; then
  answer=$(sed -n "s|^$2 ||p" "$HOME/options" 2>/dev/null)
  echo "${answer:-{\}}"
  exit 0
fi
printf '%s\n' "$*" >>"$HOME/hyprctl.log"
STUB
cat >"$sandbox/bin/karchy-notification-send" <<'STUB'
#!/bin/bash
printf '%s\0' "$@" >"$HOME/notification"
STUB
for name in karchy-notifications-wait karchy-shell systemd-detect-virt; do
  printf '#!/bin/bash\nexit 0\n' >"$sandbox/bin/$name"
done
chmod +x "$sandbox"/bin/*

failed=0
check() { # check <what> <got> <want>
  [[ $2 == "$3" ]] && return
  echo "FAIL: $1: got [$2], want [$3]"
  failed=1
}

# session NAME RENDERER: a sign-in in a home and a Hyprland session of its
# own. What is set up for it beforehand goes into $sandbox/NAME/home.
session() {
  local run=$sandbox/$1
  mkdir -p "$run/home/.config/karchy" "$run/runtime/hypr/instance"
  printf '%s' "$2" >"$sandbox/renderer"
  HOME=$run/home XDG_CONFIG_HOME=$run/home/.config XDG_RUNTIME_DIR=$run/runtime \
    HYPRLAND_INSTANCE_SIGNATURE=${3-instance} "$root/bin/karchy-hw-renderer" check >/dev/null 2>&1
}
mark() { cat "$sandbox/$1/runtime/hypr/instance/karchy-software-rendering" 2>/dev/null || echo none; }
reloads() {
  local log=$sandbox/$1/home/hyprctl.log
  [[ -f $log ]] || { echo 0; return; }
  grep -cx reload "$log"
}
# The warning's text: what follows its options and its title, each line of it
# between brackets; nothing when no warning was sent.
said() {
  local words=()
  [[ -f $sandbox/$1/home/notification ]] || return 0
  mapfile -d '' -t words <"$sandbox/$1/home/notification"
  [[ ${words[*]:0:6} == "-u normal -t 0 -g display" ]] || { echo "other options: ${words[*]:0:6}"; return; }
  printf '%s\n' "${words[7]}" | sed 's/.*/[&]/' | paste -sd ''
}
home() { mkdir -p "$sandbox/$1/home/.config/karchy"; echo "$sandbox/$1/home"; }

llvmpipe="llvmpipe (LLVM 21.1.6, 256 bits)"
off='animations:enabled {"bool": false}'
on='animations:enabled {"bool": true}'
vm="It will feel slow. This is a virtual machine without 3D graphics."
effects=$(jq -r '.["renderer.animationsOff"]' "$root/default/i18n/en/cli.json")

# ---- the sign-in check

echo "$off" >"$(home software)/options"
session software "$llvmpipe"
check "drawn in software: the session is marked with the renderer" "$(mark software)" "$llvmpipe"
check "and Hyprland reads its config again" "$(reloads software)" 1
check "the warning says why it is slow, that the animations are off and where to turn them on" "$(said software)" "[$vm][$effects]"
session software "$llvmpipe"
check "a second check in the session reloads nothing" "$(reloads software)" 1

echo "$on" >"$(home kept)/options"
session kept "$llvmpipe"
check "animations left on (Settings, a line of the person's own): the session is still marked" "$(mark kept)" "$llvmpipe"
check "and the warning doesn't say they are off" "$(said kept)" "[$vm]"

echo "$off" >"$(home chosen)/options"
echo '{"version": 1, "settings": {"animations": false}}' >"$(home chosen)/.config/karchy/accessibility.json"
session chosen "$llvmpipe"
check "animations the person turned off: the warning doesn't tell them so" "$(said chosen)" "[$vm]"

echo "$off" >"$(home quiet)/options"
mkdir -p "$(home quiet)/.local/state/karchy/toggles"
: >"$(home quiet)/.local/state/karchy/toggles/renderer-warning-off"
session quiet "softpipe"
check "the warning turned off: the session is marked all the same" "$(mark quiet)|$(reloads quiet)" "softpipe|1"
check "and nothing is shown" "$(said quiet)" ""

session card "Mesa Intel(R) Arc(tm) Graphics (MTL)"
check "drawn on a graphics card: no mark, no reload, no warning" "$(mark card)|$(reloads card)|$(said card)" "none|0|"

session unknown ""
check "no renderer to read: no mark and no reload" "$(mark unknown)|$(reloads unknown)" "none|0"

session outside "$llvmpipe" ""
check "outside a Hyprland session: no mark and no reload" "$(mark outside)|$(reloads outside)" "none|0"

# ---- the Hyprland file

# loaded MARKED [GENERATED]: animations.enabled after karchy's look, the file
# and then a generated accessibility.lua, in init.lua's order.
loaded() {
  local runtime=$sandbox/lua-$1
  mkdir -p "$runtime/hypr/instance"
  [[ $1 == marked ]] && : >"$runtime/hypr/instance/karchy-software-rendering"
  XDG_RUNTIME_DIR=$runtime HYPRLAND_INSTANCE_SIGNATURE=instance REPO=$root GENERATED=${2:-} lua - <<'LUA'
local enabled = "unset"
hl = {
  config = function(values)
    if values.animations and values.animations.enabled ~= nil then enabled = tostring(values.animations.enabled) end
  end,
  get_config = function() return 0 end,
  curve = function() end,
  animation = function() end,
}
o = { pointer_size = function() end, magnifier_settings = function() end }
local repo = os.getenv("REPO")
dofile(repo .. "/default/hypr/looknfeel.lua")
dofile(repo .. "/default/hypr/software-rendering.lua")
if os.getenv("GENERATED") ~= "" then dofile(os.getenv("GENERATED")) end
print(enabled)
LUA
}
check "a marked session: animations off" "$(loaded marked)" false
check "an unmarked one: karchy's animations" "$(loaded unmarked)" true

# Settings › Accessibility in a marked session, for real: what it generates
# is loaded after the file.
a11y_home=$sandbox/a11y
mkdir -p "$a11y_home/runtime/hypr/instance"
: >"$a11y_home/runtime/hypr/instance/karchy-software-rendering"
for name in karchy-theme-set karchy-hyprland-window-transparency; do
  printf '#!/bin/bash\nexit 0\n' >"$sandbox/bin/$name"
  chmod +x "$sandbox/bin/$name"
done
HOME=$a11y_home XDG_CONFIG_HOME=$a11y_home/.config XDG_STATE_HOME=$a11y_home/.local/state \
  XDG_RUNTIME_DIR=$a11y_home/runtime HYPRLAND_INSTANCE_SIGNATURE=instance \
  "$root/bin/karchy-settings-accessibility" set animations true >/dev/null 2>&1
check "Animation effects turned on in Settings wins over the default" \
  "$(loaded marked "$a11y_home/.local/state/karchy/hypr/accessibility.lua")" true

order=$(grep -n 'karchy.current.theme.hyprland\|default.hypr.software-rendering\|"displays", "input", "power", "accessibility"' "$root/karchy/hypr/init.lua" | sed 's/^[0-9]*:\(.*\)$/\1/' | grep -o 'theme.hyprland\|software-rendering\|accessibility' | paste -sd' ')
check "it loads after the theme and before the Settings window's files" "$order" "theme.hyprland software-rendering accessibility"
check "the session's start asks" "$(grep -c 'hl.exec_cmd("karchy-hw-renderer check")' "$root/karchy/hypr/autostart.lua")" 1

((failed == 0)) && echo "software-rendering: ok"
exit $failed
