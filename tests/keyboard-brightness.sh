#!/bin/bash
# The keyboard's backlight for a power source (Settings › Power, "Keyboard
# brightness"): `karchy-brightness-keyboard set N` and `max`, beside the
# lock's `off` and `restore`, and karchy-power-source reading shell.json's
# power.keyboard.
# Usage: tests/keyboard-brightness.sh
#
# The real karchy-brightness-keyboard and karchy-power-source run against a
# made-up backlight (a folder with `brightness` and `max_brightness`) over
# /sys/class/leds, through a stand-in brightnessctl, in a user namespace where
# this user plays root. Nothing on the machine is touched.
# shellcheck disable=SC2016 # the quoted scripts are for the stand-ins
set -u
root=$(cd "$(dirname "$0")/.." && pwd)
command -v jq >/dev/null || { echo "keyboard-brightness: jq is needed"; exit 2; }

if [[ ${KARCHY_KEYBOARD_BRIGHTNESS_INSIDE:-} != 1 ]]; then
  if ! unshare -rm true 2>/dev/null; then
    echo "skip keyboard-brightness (no user namespace here)"
    [[ -z ${CI:-} ]] || exit 1
    exit 0
  fi
  exec unshare -rm env KARCHY_KEYBOARD_BRIGHTNESS_INSIDE=1 bash "$0" "$@"
fi

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work"/{bin,run,home,sys}
mount --bind "$work/sys" /sys/class/leds || { echo "keyboard-brightness: can't stand in for /sys/class/leds"; exit 2; }
stub() { cat >"$work/bin/$1" && chmod 755 "$work/bin/$1"; }

stub brightnessctl <<'STUB'
#!/bin/bash
[[ $1 == -d ]] || exit 1
dir=/sys/class/leds/$2
shift 2
[[ -r $dir/brightness ]] || exit 1
case ${1:-} in
  get) cat "$dir/brightness" ;;
  max) cat "$dir/max_brightness" ;;
  set) [[ $2 =~ ^[0-9]+$ ]] || exit 1; echo "$2" >"$dir/brightness" ;;
  *) exit 1 ;;
esac
STUB
for quiet in karchy-osd karchy-powerprofiles-set karchy-brightness-display karchy-shell; do
  stub "$quiet" <<'STUB'
#!/bin/bash
exit 0
STUB
done
stub karchy-hw-display <<'STUB'
#!/bin/bash
exit 1
STUB

export HOME=$work/home XDG_RUNTIME_DIR=$work/run KARCHY_PATH=$root PATH=$work/bin:$root/bin:/usr/bin
unset XDG_CONFIG_HOME XDG_STATE_HOME

fails=0
is() { if [[ $2 == "$3" ]]; then echo "ok   $1"; else echo "FAIL $1: got [$2], want [$3]"; fails=1; fi; }
keyboard() { karchy-brightness-keyboard "$@" 2>/dev/null; }
level() { cat "$work/sys/$device/brightness"; }
# A keyboard with that many levels above off, lit at `now`.
make() { rm -rf "${work:?}"/sys/* "${work:?}"/run/*; device=$1; mkdir -p "$work/sys/$device"; echo "$2" >"$work/sys/$device/max_brightness"; echo "$3" >"$work/sys/$device/brightness"; }

# No keyboard backlight: nothing to say or set.
keyboard max >/dev/null; is "no backlight: max fails" "$?" 1
keyboard set 50; is "no backlight: set fails" "$?" 1
keyboard get >/dev/null; is "no backlight: get fails (the panel shows no slider)" "$?" 1

# A Framework's: 100 levels.
make framework_laptop::kbd_backlight 100 30
is "max: the highest level" "$(keyboard max)" 100
keyboard set 0; is "set 0: off" "$(level)" 0
keyboard set 50; is "set 50: half" "$(level)" 50
keyboard set 100; is "set 100: full" "$(level)" 100
for wrong in "" x -1 101 50%; do
  keyboard set "$wrong"; is "set '$wrong' is refused, the level stays" "$? $(level)" "1 100"
done

# A keyboard with off and two steps: the nearest step, and never off for a
# level above off.
make tpacpi::kbd_backlight 2 0
is "two steps: max" "$(keyboard max)" 2
keyboard set 50; is "two steps: 50% is the first" "$(level)" 1
keyboard set 100; is "two steps: 100% is the second" "$(level)" 2
keyboard set 10; is "two steps: 10% is lit, at the first" "$(level)" 1
keyboard set 0; is "two steps: 0 is off" "$(level)" 0
make asus::kbd_backlight 3 0
keyboard set 33; is "three steps: 33% is the first" "$(level)" 1
keyboard set 67; is "three steps: 67% is the second" "$(level)" 2
# The display panel's slider: `get` gives the level and the highest one, and
# its stops are the keyboard's own (100/3 is the first step), as the keys'.
is "get: the level and the highest" "$(keyboard get)" "2 3"
keyboard set 33.333; is "a fraction is refused" "$?" 1
keyboard --no-osd up; is "the key's step from the panel's level" "$(keyboard get)" "3 3"

# While the lock has the keys dark, the level waits for the wake.
make framework_laptop::kbd_backlight 100 30
keyboard off; is "off: dark" "$(level)" 0
keyboard set 80; is "set while dark: the keys stay dark" "$(level)" 0
keyboard off; is "…and through another blanking" "$(level)" 0
keyboard restore; is "restore: the level set meanwhile, not the one from before" "$(level)" 80
keyboard off; keyboard set 0; keyboard restore; is "off set while dark: stays off at the wake" "$(level)" 0
keyboard set 40; keyboard off; keyboard restore; is "nothing set while dark: the level from before" "$(level)" 40
keyboard off; is "get while dark: the level the keys come back at" "$(keyboard get)" "40 100"; keyboard restore

# karchy-power-source: the source's level from shell.json, once.
mkdir -p "$HOME/.config/karchy"
config() { echo "$1" >"$HOME/.config/karchy/shell.json"; }
config '{"version": 1}'
karchy-power-source battery; is "karchy's default: the keyboard is left as it is" "$(level)" 40
config '{"version": 1, "power": {"keyboard": {"battery": 0, "ac": 60}}}'
karchy-power-source battery; is "unplugged: the battery's level (off)" "$(level)" 0
karchy-power-source ac; is "plugged in: the AC level" "$(level)" 60
config '{"version": 1, "power": {"keyboard": {"battery": -1, "ac": "x"}}}'
karchy-power-source battery; karchy-power-source ac; is "-1 and junk leave it as it is" "$(level)" 60
config '{"version": 1, "power": {"keyboard": {"battery": 20}}}'
keyboard off
karchy-power-source battery; is "unplugged while locked and dark: the keys stay dark" "$(level)" 0
keyboard restore; is "…and come back at the battery's level" "$(level)" 20
# The session's start applies a source only when it changed while nothing ran.
echo 90 >"$work/sys/$device/brightness"
karchy-power-source session 2>/dev/null; is "session start (no UPower answer here): nothing changes" "$(level)" 90

(( fails )) || echo "keyboard-brightness: all as expected"
exit "$fails"
