#!/bin/bash
# Settings › Power's command and what applies its choices when the charger
# goes in or out: karchy-settings-power, karchy-powerprofiles-set,
# karchy-power-source and the root helper system/power/power-settings.
# Usage: tests/settings-power.sh
#        tests/settings-power.sh --machine <dir> laptop|desktop <command>...
#
# Runs as an ordinary user and changes nothing on the machine: everything
# happens in a user namespace where this user plays root, with a made-up
# home, /etc/systemd, /etc/UPower and /run, the checkout's root helper in
# /usr/lib/karchy, karchy-laptop's drop-ins where the package puts them, and
# made-up programs over the ones that need a real battery, daemon or screen:
#   busctl            UPower (a battery or none, on battery or not, its
#                     charge, and what it will do at the critical battery
#                     level: by default no answer, so the files are read),
#                     logind's lid properties, the running profile
#   powerprofilesctl  the profiles this machine has; `set` is recorded
#   brightnessctl     `set` is recorded
#   karchy-hw-display, karchy-hw-laptop, karchy-hibernation-available
#                     what the test says this machine has
#   karchy-brightness-keyboard
#                     a keyboard backlight where the test says there is one
#                     (the file `keyboard` holds its highest level); `set`
#                     is recorded. The real one is tests/keyboard-brightness.sh's
#   hyprctl, karchy-shell, systemctl
#                     answer and do nothing
#   pkexec            runs the helper as it is (this user is root here)
#   framework_tool    a Framework laptop's embedded controller: the charge
#                     limit it holds is /run/t/ec-limit; with /run/t/ec-broken
#                     it answers with the old one, as when it can't be reached
#   upower            one battery, BAT0, for karchy-battery-status
# and a made-up /sys/class/power_supply and DMI vendor, for the charge limit
# (karchy-laptop's root helper system/laptop/charge-limit).
# jq and systemd-analyze are the real ones, so the drop-ins are read as
# systemd reads them.
#
# --machine runs a command on such a made-up machine kept in <dir> (made as a
# laptop, plugged in at 80%, or as a desktop, when the folder is new), so the
# commands and the Settings page can be tried on a computer without a
# battery:
#   tests/settings-power.sh --machine /tmp/m laptop karchy-settings-power status
#   touch /tmp/m/t/on-battery; echo 12 >/tmp/m/t/percent     # unplug it, drain it
# What the machine is and what was done to it are the files in <dir>/t (see
# the busctl stand-in below) and <dir>/t/log.
# shellcheck disable=SC2016 # the quoted scripts are for the inner shells
set -u
root=$(cd "$(dirname "$0")/.." && pwd)
for needed in jq unshare systemd-analyze; do
  command -v "$needed" >/dev/null || { echo "settings-power: $needed is needed"; exit 2; }
done

machine="" kind=""
if [[ ${1:-} == --machine ]]; then
  [[ $# -ge 4 && ( $3 == laptop || $3 == desktop ) ]] || { sed -n '5,6s/^# *//p' "$0" >&2; exit 2; }
  mkdir -p "$2" || exit 2
  machine=$(realpath "$2") kind=$3
  shift 3
fi

if [[ -n $machine ]]; then
  sandbox=$machine
else
  sandbox=$(mktemp -d)
  trap 'chmod -R u+rwx "$sandbox" 2>/dev/null; rm -rf "$sandbox"' EXIT
fi
new=0
[[ -d $sandbox/t ]] || new=1
# The drop-in folders are made in the overlay's upper layer: this user can't
# make them inside the real, root-owned /usr/lib/systemd.
mkdir -p "$sandbox"/{etc.up,etc.work,bin.up,bin.work,lib.up/karchy,lib.up/systemd/system-sleep,lib.work,home,t,power_supply,etc-karchy} \
  "$sandbox"/{etc-systemd,etc-upower/UPower.conf.d,lib-logind,lib-sleep} "$sandbox"/lib.up/systemd/{logind,sleep}.conf.d
install -m755 "$root/system/power/power-settings" "$sandbox/lib.up/karchy/power-settings"
install -m755 "$root/system/laptop/charge-limit" "$sandbox/lib.up/karchy/charge-limit"
install -m755 "$root/system/laptop/charge-limit-wake" "$sandbox/lib.up/systemd/system-sleep/karchy-charge-limit"
[[ -e $sandbox/vendor ]] || echo "Example Computer" >"$sandbox/vendor"
install -Dm644 "$root/system/laptop/logind.conf" "$sandbox/laptop/logind.conf"
install -Dm644 "$root/system/laptop/sleep.conf" "$sandbox/laptop/sleep.conf"
install -Dm644 "$root/system/laptop/upower.conf" "$sandbox/laptop/upower.conf"
# UPower's own main file, as the upower package ships it (the keys karchy
# cares about): a drop-in overrides only keys this file has.
if [[ ! -e $sandbox/etc-upower/UPower.conf ]]; then
  printf '%s\n' '[UPower]' 'UsePercentageForPolicy=true' 'PercentageLow=20.0' 'PercentageCritical=5.0' \
    'PercentageAction=2.0' 'AllowRiskyCriticalPowerAction=false' 'CriticalPowerAction=Auto' >"$sandbox/etc-upower/UPower.conf"
fi
if (( new )) && [[ $kind == laptop ]]; then
  touch "$sandbox"/t/{battery,backlight,hibernation}
  # A battery whose driver takes a charge limit.
  mkdir -p "$sandbox/power_supply/BAT0"
  echo Battery >"$sandbox/power_supply/BAT0/type"
  echo 100 >"$sandbox/power_supply/BAT0/charge_control_end_threshold"
  echo 80 >"$sandbox/t/percent"
  echo 100 >"$sandbox/t/keyboard"
  printf '%s\n' power-saver balanced performance >"$sandbox/t/profiles"
  install -m644 "$sandbox/laptop/logind.conf" "$sandbox/lib-logind/30-karchy-laptop.conf"
  install -m644 "$sandbox/laptop/sleep.conf" "$sandbox/lib-sleep/30-karchy-laptop.conf"
  install -m644 "$sandbox/laptop/upower.conf" "$sandbox/etc-upower/UPower.conf.d/50-karchy-laptop.conf"
fi

stub() { cat >"$sandbox/bin.up/$1" && chmod 755 "$sandbox/bin.up/$1"; }

# What the machine is, as files in /run/t: `battery` (present), `on-battery`,
# `percent`, `profile` (running). logind's lid properties are what its
# configuration says, as after the reload the helper asks for.
stub busctl <<'STUB'
#!/bin/bash
t=/run/t
# What the running UPower says it will do, when the test has it say so.
if [[ $1 == call && "$*" == *GetCriticalAction ]]; then
  [[ -s $t/critical-action ]] || exit 1
  echo "s \"$(cat $t/critical-action)\""
  exit 0
fi
[[ $1 == get-property ]] || exit 1
lid() { systemd-analyze cat-config systemd/logind.conf 2>/dev/null | sed -n "s/^$1=//p" | tail -n 1; }
case "$2 $4" in
  "org.freedesktop.UPower org.freedesktop.UPower")
    [[ -e $t/on-battery ]] && echo "b true" || echo "b false" ;;
  "org.freedesktop.UPower org.freedesktop.UPower.Device")
    shift 4
    for property in "$@"; do
      case $property in
        Type) [[ -e $t/battery ]] && echo "u 2" || echo "u 0" ;;
        PowerSupply | IsPresent) [[ -e $t/battery ]] && echo "b true" || echo "b false" ;;
        Percentage) echo "d $(cat $t/percent 2>/dev/null || echo 0)" ;;
      esac
    done ;;
  "org.freedesktop.login1 org.freedesktop.login1.Manager")
    case $5 in
      HandleLidSwitch) value=$(lid HandleLidSwitch); echo "s \"${value:-suspend}\"" ;;
      HandleLidSwitchExternalPower)
        value=$(lid HandleLidSwitchExternalPower)
        echo "s \"${value:-$(lid HandleLidSwitch)}\"" ;;
      HandleLidSwitchDocked) value=$(lid HandleLidSwitchDocked); echo "s \"${value:-ignore}\"" ;;
    esac ;;
  "net.hadess.PowerProfiles net.hadess.PowerProfiles")
    [[ -e $t/profiles ]] || exit 1
    echo "s \"$(cat $t/profile 2>/dev/null || echo balanced)\"" ;;
  *) exit 1 ;;
esac
STUB
stub powerprofilesctl <<'STUB'
#!/bin/bash
t=/run/t
[[ -e $t/profiles ]] || exit 1
case $1 in
  list)
    for name in $(tac $t/profiles); do
      [[ $name == "$(cat $t/profile 2>/dev/null || echo balanced)" ]] && mark="*" || mark=" "
      printf '%s %s:\n    Driver:     fake\n\n' "$mark" "$name"
    done ;;
  set) echo "$2" >$t/profile; echo "profile $2" >>$t/log ;;
esac
STUB
stub brightnessctl <<'STUB'
#!/bin/bash
echo "brightness $*" >>/run/t/log
STUB
stub karchy-hw-display <<'STUB'
#!/bin/bash
[[ -e /run/t/backlight ]] && echo fake_bl
STUB
stub karchy-brightness-keyboard <<'STUB'
#!/bin/bash
[[ -s /run/t/keyboard ]] || exit 1
case $1 in
  max) cat /run/t/keyboard ;;
  set) echo "keyboard $2" >>/run/t/log ;;
esac
STUB
stub karchy-hw-laptop <<'STUB'
#!/bin/bash
[[ -e /run/t/battery ]]
STUB
stub karchy-hibernation-available <<'STUB'
#!/bin/bash
[[ -e /run/t/hibernation ]]
STUB
stub hyprctl <<'STUB'
#!/bin/bash
[[ $1 == binds ]] && echo '[{"key": "XF86PowerOff", "modmask": 0, "description": "Power menu"}]'
exit 0
STUB
# The screensaver's launcher asking the shell to show it is recorded.
stub karchy-shell <<'STUB'
#!/bin/bash
if [[ $1 == screensaver && $2 == show ]]; then
  echo "screensaver would start" >>/run/t/log
  echo ok
fi
exit 0
STUB
stub systemctl <<'STUB'
#!/bin/bash
echo "systemctl $*" >>/run/t/log
STUB
stub pkexec <<'STUB'
#!/bin/bash
exec "$@"
STUB
stub framework_tool <<'STUB'
#!/bin/bash
t=/run/t
[[ $1 == --charge-limit ]] || exit 1
echo "framework_tool $*" >>$t/log
if [[ -n ${2:-} && ! -e $t/ec-broken ]]; then
  echo "$2" >$t/ec-limit
elif [[ -e $t/ec-broken ]]; then
  echo "Failed to communicate with EC. Reason: \"timeout\""
fi
echo "Minimum 0%, Maximum $(cat $t/ec-limit 2>/dev/null || echo 100)%"
STUB
stub upower <<'STUB'
#!/bin/bash
t=/run/t
case $1 in
  -e) [[ -e $t/battery ]] && echo /org/freedesktop/UPower/devices/battery_BAT0 ;;
  -i)
    cat <<INFO
  native-path:          BAT0
  power supply:         yes
  battery
    present:             yes
    state:               $(cat $t/battery-state 2>/dev/null || echo charging)
    energy:              40 Wh
    energy-full:         50 Wh
    energy-rate:         0.1 W
    percentage:          $(cat $t/percent 2>/dev/null || echo 80)%
    charge-start-threshold:        75%
    charge-end-threshold:          80%
INFO
    [[ -e $t/upower-limit-on ]] && echo "    charge-threshold-enabled:      yes"
    ;;
esac
exit 0
STUB

inside='
  sandbox=$1; shift
  mount -t overlay overlay -o "lowerdir=/etc,upperdir=$sandbox/etc.up,workdir=$sandbox/etc.work" /etc &&
    mount -t overlay overlay -o "lowerdir=/usr/bin,upperdir=$sandbox/bin.up,workdir=$sandbox/bin.work" /usr/bin &&
    mount -t overlay overlay -o "lowerdir=/usr/lib,upperdir=$sandbox/lib.up,workdir=$sandbox/lib.work" /usr/lib &&
    mount -t tmpfs tmpfs /run || exit 90
  mkdir -p /run/t /etc/systemd /etc/UPower /etc/karchy
  for made in etc-systemd:/etc/systemd etc-upower:/etc/UPower t:/run/t \
    lib-logind:/usr/lib/systemd/logind.conf.d lib-sleep:/usr/lib/systemd/sleep.conf.d \
    etc-karchy:/etc/karchy power_supply:/sys/class/power_supply vendor:/sys/class/dmi/id/sys_vendor; do
    mount --bind "$sandbox/${made%%:*}" "${made#*:}" || exit 90
  done
  checkout=$1; shift
  export HOME=$sandbox/home KARCHY_PATH=$checkout LAPTOP=$sandbox/laptop PATH=$sandbox/bin.up:$checkout/bin:/usr/bin
  export XDG_RUNTIME_DIR=/run/t
  unset XDG_CONFIG_HOME XDG_STATE_HOME KARCHY_POWERPROFILES_STATE_DIR
  exec "$@"'
if ! unshare -rm bash -c "$inside" _ "$sandbox" "$root" true 2>/dev/null; then
  echo "skip settings-power (no user namespace with an overlay here)"
  # A check that didn't run must not pass where nobody reads the output.
  [[ -z ${CI:-} ]] || exit 1
  exit 0
fi

if [[ -n $machine ]]; then
  exec unshare -rm bash -c "$inside" _ "$sandbox" "$root" "$@"
fi

cat >"$sandbox/cases" <<'CASES'
set -u
t=/run/t
fails=0
ok() { echo "ok   $1"; }
bad() { echo "FAIL $1"; fails=1; }
# is <name> <got> <want>
is() { if [[ $2 == "$3" ]]; then ok "$1"; else bad "$1: got [$2], want [$3]"; fi; }
power() { karchy-settings-power "$@" 2>$t/err; }
value() { power status | jq -r --arg k "$1" '.values[$k] // "none"'; }
field() { power status | jq -c "$1"; }
log() { cat $t/log 2>/dev/null | tr '\n' ';'; }
clear_log() { rm -f $t/log; }
shell_json() { jq -c "$1" "$HOME/.config/karchy/shell.json" 2>/dev/null || echo missing; }
refused() { # <name> <words stderr must hold> <arguments...>
  local name=$1 words=$2 code=0
  shift 2
  power "$@" >/dev/null || code=$?
  if ((code != 0)) && grep -q -- "$words" $t/err; then ok "$name"; else bad "$name: exit $code, stderr [$(cat $t/err)]"; fi
}
sleep_file=/etc/systemd/sleep.conf.d/60-karchy-settings.conf
profiles_dir=$HOME/.local/state/karchy/powerprofiles

# ------------------------------------------------- a desktop: no battery
is "desktop: no battery, no profiles, no backlight" \
  "$(field '[.battery, .lid, .hibernation, .backlight, .profiles, .source]')" '[false,false,false,false,[],"ac"]'
is "desktop: no profile settings to show" "$(value profile.ac)" none
is "desktop: brightness is left alone" "$(value brightness.ac)" 0
is "desktop: the screensaver at karchy's 150 seconds, the screen off and the lock at 300" \
  "$(value screensaver.ac) $(value screenOff.ac) $(value lock.ac) $(value sleep.ac)" "150 300 300 0"
is "desktop: nothing saved" "$(field .saved)" '{}'
is "desktop: no keyboard backlight, and its level is left alone" "$(field '[.keyboard, .keyboardLevels]') $(value keyboard.ac)" "[false,0] keep"
refused "desktop: a keyboard brightness can't be set" "no keyboard backlight" set keyboard.ac off
is "desktop: a dimmed screen is at 10%" "$(value dimBrightness)" 10
refused "desktop: a power mode can't be set" "no power modes" set profile.ac balanced
is "desktop: no charge limit to show" "$(field .chargeLimit) $(value chargeLimit)" "false none"
refused "desktop: a charge limit can't be set" "can't stop charging early" set chargeLimit 80

# ------------------------------------------------- a laptop, plugged in
touch $t/battery $t/backlight $t/hibernation
echo 80 >$t/percent
echo 100 >$t/keyboard
printf '%s\n' power-saver balanced performance >$t/profiles
install -m644 "$LAPTOP/logind.conf" /usr/lib/systemd/logind.conf.d/30-karchy-laptop.conf
install -m644 "$LAPTOP/sleep.conf" /usr/lib/systemd/sleep.conf.d/30-karchy-laptop.conf
install -m644 "$LAPTOP/upower.conf" /etc/UPower/UPower.conf.d/50-karchy-laptop.conf

is "laptop: what it has" "$(field '[.battery, .lid, .hibernation, .backlight, .profiles]')" \
  '[true,true,true,true,["power-saver","balanced","performance"]]'
is "laptop: Balanced on both sources until one is picked" "$(value profile.battery)/$(value profile.ac)" balanced/balanced
is "laptop: hibernates after 2 hours" "$(value hibernateAfter)" 120
is "laptop: stays asleep while plugged in (karchy-laptop's drop-in)" "$(value hibernate.ac)" never
is "laptop: nothing saved, nothing foreign" "$(field '[.saved, .foreign]')" '[{},[]]'

# The other source's profile is remembered and waits for that source.
power set profile.battery power-saver >/dev/null
is "profile.battery set on AC: remembered" "$(cat "$profiles_dir/battery")" power-saver
is "profile.battery set on AC: the running profile is left alone" "$(log)" ""
is "profile.battery: reported, and counted as a choice" "$(field '[.values["profile.battery"], .saved]')" \
  '["power-saver",{"profile.battery":"power-saver"}]'
is "profile.battery: not written to power.json" "$(ls "$HOME/.config/karchy" 2>/dev/null | tr '\n' ' ')" ""
power set profile.ac performance >/dev/null
is "profile.ac set on AC: switched at once" "$(log)" "profile performance;"
is "the running profile is reported" "$(field .profile)" '"performance"'
refused "a profile that isn't one" "It takes" set profile.ac turbo
refused "a refused value names what the setting takes" "never, or seconds idle (10 to 86400)" set lock.ac 0
printf '%s\n' power-saver balanced >$t/profiles
refused "a profile this machine lacks" "no performance mode" set profile.battery performance
is "a remembered profile the machine lost reads as Balanced" "$(value profile.ac)" balanced
printf '%s\n' power-saver balanced performance >$t/profiles

# Screen brightness for each source.
clear_log
power set brightness.battery 40 >/dev/null
is "brightness.battery set on AC: written to shell.json" "$(shell_json .power.brightness)" '{"battery":40}'
is "brightness.battery set on AC: the screen is left alone" "$(log)" ""
is "brightness.battery: in effect and recorded" "$(field '[.values["brightness.battery"], .saved["brightness.battery"]]')" '[40,40]'
power set brightness.ac 80 >/dev/null
is "brightness.ac set on AC: the screen follows at once" "$(log)" "brightness -d fake_bl set 80%;"
power set brightness.ac keep >/dev/null
is "brightness.ac keep: taken out of shell.json and the record" \
  "$(shell_json .power.brightness)$(field '.saved | has("brightness.ac")')" '{"battery":40}false'
for wrong in 0 101 4x -5 ""; do refused "brightness '$wrong' is refused" "It takes" set brightness.ac "$wrong"; done
jq '.power.brightness.battery = 55' "$HOME/.config/karchy/shell.json" >$t/edit && cp $t/edit "$HOME/.config/karchy/shell.json"
is "a brightness edited by hand in shell.json is what is shown" "$(value brightness.battery)" 55
power set lock.ac 600 >/dev/null
is "…and it is the user's now: the record forgets it" "$(field '.saved | has("brightness.battery")')" false
power set brightness.battery 40 >/dev/null
power set lock.ac 300 >/dev/null

# The keyboard's backlight for each source: left as it is, off, or a level.
clear_log
is "keyboard: this laptop has one, with 100 levels; left as it is on both sources" \
  "$(field '[.keyboard, .keyboardLevels]') $(value keyboard.battery)/$(value keyboard.ac)" "[true,100] keep/keep"
power set keyboard.battery off >/dev/null
is "keyboard.battery off set on AC: written to shell.json, in effect, recorded" \
  "$(shell_json .power.keyboard) $(field '[.values["keyboard.battery"], .saved["keyboard.battery"]]')" '{"battery":0} ["off","off"]'
is "keyboard.battery set on AC: the keyboard is left alone" "$(log)" ""
power set keyboard.ac 50 >/dev/null
is "keyboard.ac set on AC: the keyboard follows at once" "$(log) $(value keyboard.ac)" "keyboard 50; 50"
clear_log
power set keyboard.ac off >/dev/null
is "keyboard.ac off: the keyboard goes dark at once" "$(log)" "keyboard 0;"
clear_log
power set keyboard.ac keep >/dev/null
is "keyboard.ac keep: taken out of shell.json and the record, the keyboard left alone" \
  "$(shell_json .power.keyboard)$(field '.saved | has("keyboard.ac")')[$(log)]" '{"battery":0}false[]'
for wrong in 101 4x -5 ""; do refused "keyboard '$wrong' is refused" "It takes" set keyboard.ac "$wrong"; done
edit_shell() { jq "$1" "$HOME/.config/karchy/shell.json" >$t/edit && cp $t/edit "$HOME/.config/karchy/shell.json"; }
edit_shell '.power.keyboard.ac = 30'
is "a keyboard level edited by hand in shell.json is what is shown" "$(value keyboard.ac)" 30
edit_shell '.power.keyboard.ac = "x"'
is "…and junk there leaves the keyboard as it is" "$(value keyboard.ac)" keep
edit_shell 'del(.power.keyboard.ac)'
rm $t/keyboard
is "no keyboard backlight: the page has no row for it" "$(field .keyboard)" false
echo 100 >$t/keyboard

# The brightness a dimmed screen gets: one level for both sources.
is "dimBrightness: karchy's 10%" "$(value dimBrightness)" 10
power set dimBrightness 25 >/dev/null
is "dimBrightness 25: written to shell.json, in effect, recorded" \
  "$(shell_json .idle.dimBrightness) $(field '[.values.dimBrightness, .saved.dimBrightness]')" "25 [25,25]"
edit_shell '.idle.dimBrightness = 40'
is "a level edited by hand in shell.json is what is shown" "$(value dimBrightness)" 40
power set lock.ac 600 >/dev/null
is "…and it is the user's now: the record forgets it" "$(field '.saved | has("dimBrightness")')" false
power set lock.ac 300 >/dev/null
edit_shell '.idle.dimBrightness = 150'
is "a level out of range by hand: karchy's 10%, as the idle service reads it" "$(value dimBrightness)" 10
power set dimBrightness 10 >/dev/null
is "dimBrightness back at karchy's: out of shell.json and the record" \
  "$(shell_json '.idle | has("dimBrightness")')$(field '.saved | has("dimBrightness")')" falsefalse
for wrong in 0 100 4x -5 ""; do refused "dimBrightness '$wrong' is refused" "It takes" set dimBrightness "$wrong"; done

# The charger goes out, and in again.
clear_log
touch $t/on-battery
karchy-power-source battery
is "unplugged: the battery's profile, keyboard and screen brightness" "$(log)" "profile power-saver;keyboard 0;brightness -d fake_bl set 40%;"
is "status names the source in use" "$(field .source)" '"battery"'
clear_log
rm $t/on-battery
karchy-power-source ac
is "plugged in: the AC profile, and the screen and the keyboard left as they are" "$(log)" "profile performance;"
rm $t/backlight
clear_log
touch $t/on-battery
karchy-power-source battery
is "no backlight: the profile and the keyboard" "$(log)" "profile power-saver;keyboard 0;"
touch $t/backlight
is "karchy-power-source wants a source" "$(karchy-power-source 2>&1; echo $?)" "Usage: karchy-power-source <ac|battery> | session
1"

# The session's start: the source the last run applied is kept, and only a
# different one is applied (a charger pulled or plugged in while the computer
# was off). Here the last run was on battery.
source_file=$HOME/.local/state/karchy/power-source
is "each run keeps its source" "$(<"$source_file")" battery
power set brightness.ac 70 >/dev/null
clear_log
karchy-power-source session
is "start on the same source: nothing set, the screen as it is" "$(log)" ""
rm $t/on-battery
clear_log
karchy-power-source session
is "start plugged in after a shutdown on battery: the AC profile and brightness" "$(log)" "profile performance;brightness -d fake_bl set 70%;"
is "…and plugged in is kept" "$(<"$source_file")" ac
clear_log
karchy-power-source session
is "…once: the next start changes nothing" "$(log)" ""
touch $t/on-battery
rm "$source_file"
clear_log
karchy-power-source session
is "nothing kept yet (the first session): nothing set, the source kept" "$(log) $(<"$source_file")" " battery"
power set brightness.ac keep >/dev/null

# Dimming before the screen turns off, for each source: karchy's is 30
# seconds before on battery and never plugged in.
is "dim: 30 seconds before on battery, never plugged in" "$(value dim.battery)/$(value dim.ac)" 30/0
power set dim.battery 60 >/dev/null
is "dim.battery 60: written for the battery only" "$(shell_json '[.idle.battery.dim, .idle.ac.dim]') $(value dim.battery)/$(value dim.ac)" "[60,null] 60/0"
power set dim.ac 30 >/dev/null
is "dim.ac 30: written for plugged in, and recorded" "$(shell_json .idle.ac.dim) $(field '[.saved["dim.battery"], .saved["dim.ac"]]')" "30 [60,30]"
power set dim.ac never >/dev/null
is "dim.ac never: karchy's again, out of shell.json and the record" "$(shell_json .idle.ac.dim) $(value dim.ac) $(field '.saved | has("dim.ac")')" "null 0 false"
for wrong in 4 601 0 x 30s ""; do refused "dim '$wrong' is refused" "It takes" set dim.ac "$wrong"; done
power set dim.battery 30 >/dev/null
is "dim.battery back at karchy's: out of shell.json and the record" "$(shell_json '.idle | has("battery")')$(field '.saved | has("dim.battery")')" falsefalse
jq '.idle.dim = 10' "$HOME/.config/karchy/shell.json" >$t/edit && cp $t/edit "$HOME/.config/karchy/shell.json"
is "idle.dim edited by hand: battery, plugged in keeps karchy's never" "$(value dim.battery)/$(value dim.ac)" "10/0"
power set dim.ac 120 >/dev/null
is "one source set apart from a shared time by hand" "$(value dim.battery)/$(value dim.ac)" 10/120
jq 'del(.idle.dim)' "$HOME/.config/karchy/shell.json" >$t/edit && cp $t/edit "$HOME/.config/karchy/shell.json"

# The screensaver, for each source (D-176, D-220): never on battery; plugged
# in karchy's 150 seconds where something else happens, never where nothing
# does.
edit_shell() { jq "$1" "$HOME/.config/karchy/shell.json" >$t/edit && cp $t/edit "$HOME/.config/karchy/shell.json"; }
savers() { echo "$(value screensaver.battery)/$(value screensaver.ac)"; }
own_saver() { echo "$(shell_json '.idle.ac | has("screensaver")')$(field '.saved | has("screensaver.ac")')"; }
shell_before=$(shell_json .)
is "screensaver: never on battery, 150 seconds plugged in" "$(savers)" 0/150
is "…and that is no choice: nothing written or recorded" "$(shell_json '.idle | has("battery")')$(field '.saved | has("screensaver.battery")')" falsefalse
power set screenOff.ac never >/dev/null
is "screen-off at Never plugged in: the session still locks, so the screensaver stays" "$(savers)" 0/150
power set lock.ac never >/dev/null
is "…and the lock at Never too (sleep is Never plugged in): nothing happens there, so no screensaver" "$(savers)" 0/0
is "that is the report's shell.json" "$(shell_json '.idle.ac | {lock, screenOff}')" '{"lock":0,"screenOff":0}'
is "the default is no choice: nothing written or recorded for it" "$(own_saver)" falsefalse
power set sleep.ac 1800 >/dev/null
is "sleep plugged in is something happening: the screensaver is back" "$(savers)" 0/150
power set sleep.ac never >/dev/null
is "…and gone with it" "$(savers)" 0/0
# A choice wins over the default, in both directions.
power set screensaver.ac 300 >/dev/null
is "a time chosen where nothing else happens: written, in effect, recorded" \
  "$(shell_json .idle.ac.screensaver) $(savers) $(field '.saved["screensaver.ac"]')" "300 0/300 300"
power set lock.ac 600 >/dev/null
is "…and kept when something happens again" "$(savers)" 0/300
power set screensaver.ac 150 >/dev/null
is "karchy's time where something happens is the default: out of shell.json and the record" "$(own_saver) $(savers)" "falsefalse 0/150"
power set screensaver.ac never >/dev/null
is "Never chosen where something happens: written, in effect, recorded" \
  "$(shell_json .idle.ac.screensaver) $(savers) $(field '.saved["screensaver.ac"]')" "0 0/0 0"
power set lock.ac never >/dev/null
is "…and still a choice where nothing happens" "$(shell_json .idle.ac.screensaver) $(field '.saved["screensaver.ac"]')" "0 0"
power set screensaver.ac 150 >/dev/null
is "karchy's time chosen where nothing happens: a choice, and it is what runs" \
  "$(shell_json .idle.ac.screensaver) $(savers) $(field '.saved["screensaver.ac"]')" "150 0/150 150"
power set screensaver.ac never >/dev/null
is "Never where nothing happens is the default: nothing kept" "$(own_saver) $(savers)" "falsefalse 0/0"
power set screensaver.battery 600 >/dev/null
is "screensaver.battery: the battery only" "$(shell_json .idle.battery.screensaver) $(savers)" "600 600/0"
power set screensaver.battery 150 >/dev/null
is "karchy's time chosen on battery: a choice there, written and recorded" \
  "$(shell_json .idle.battery.screensaver) $(savers) $(field '.saved["screensaver.battery"]')" "150 150/0 150"
power set screensaver.battery never >/dev/null
is "…and back at Never, karchy's: nothing of the battery's kept" "$(shell_json '.idle | has("battery")')$(field '.saved | has("screensaver.battery")')" falsefalse
# A time kept from before the battery's default was Never stays as chosen.
edit_shell '.idle.battery.screensaver = 600'
is "idle.battery.screensaver already in shell.json: kept" "$(savers)" 600/0
edit_shell 'del(.idle.battery)'
for wrong in 9 86401 0 x 30s ""; do refused "screensaver '$wrong' is refused" "It takes" set screensaver.ac "$wrong"; done
# A shared idle.screensaver written by hand keeps working, for both sources;
# karchy's own time there is the default and follows the rule.
edit_shell '.idle.screensaver = 900'
is "idle.screensaver edited by hand: both sources, also where nothing else happens" "$(savers)" 900/900
power set screensaver.battery never >/dev/null
is "Never on battery beside a shared time: a choice, written" "$(shell_json .idle.battery.screensaver) $(savers)" "0 0/900"
power set screensaver.battery 900 >/dev/null
power set screensaver.ac never >/dev/null
is "one source set apart from the shared time" "$(shell_json '[.idle.screensaver, .idle.ac.screensaver]') $(savers)" "[900,0] 900/0"
power set screensaver.ac 900 >/dev/null
is "…and back to it: nothing of its own kept, the shared time stays" "$(shell_json '[.idle.screensaver, (.idle.ac | has("screensaver"))]')" "[900,false]"
edit_shell '.idle.screensaver = 0'
is "idle.screensaver 0 by hand: never on both sources" "$(savers)" 0/0
edit_shell '.idle.screensaver = 150'
is "idle.screensaver 150 by hand is karchy's own: the rule decides" "$(savers)" 0/0
edit_shell 'del(.idle.screensaver)'
power set screenOff.ac 300 >/dev/null
power set lock.ac 300 >/dev/null
is "back as it was: shell.json holds nothing of the screensaver" "$(shell_json .)" "$shell_before"

# Power saver at the first battery warning: karchy's default, off a choice.
power set profile.battery performance >/dev/null
is "battery.saver is on until turned off, and no choice" "$(value battery.saver)$(field '.saved | has("battery.saver")')" onfalse
echo 10 >$t/percent
clear_log
karchy-powerprofiles-set battery
is "by default: Power saver on a low battery" "$(log)" "profile power-saver;"
is "…and the battery's own profile is still remembered" "$(cat "$profiles_dir/battery")" performance
clear_log
power set battery.saver off >/dev/null
is "battery.saver off: written, recorded" "$(shell_json .battery.saver)$(field '.saved["battery.saver"]')" 'false"off"'
is "battery.saver off while low on battery: the battery's profile at once" "$(log)" "profile performance;"
clear_log
karchy-powerprofiles-set battery
is "saver off: a low battery keeps its profile" "$(log)" "profile performance;"
# A choice from when off was the default: on, recorded and written.
jq '.settings["battery.saver"] = "on"' "$HOME/.config/karchy/power.json" >$t/edit && cp $t/edit "$HOME/.config/karchy/power.json"
jq '.battery.saver = true' "$HOME/.config/karchy/shell.json" >$t/edit && cp $t/edit "$HOME/.config/karchy/shell.json"
is "an old record of \"on\" is the default now, so no choice" "$(value battery.saver)$(field '.saved | has("battery.saver")')" onfalse
clear_log
power set battery.saver on >/dev/null
is "battery.saver on: the default, so nothing kept" "$(shell_json '.battery | has("saver")')$(field '.saved | has("battery.saver")')" falsefalse
is "battery.saver on while low on battery: Power saver at once" "$(log)" "profile power-saver;"
for name in karchy-battery-running-low; do
  for level in 16:1 15:0 15.4:0 15.6:1; do
    echo "${level%:*}" >$t/percent
    "$name"; is "the battery is low at ${level%:*}%: ${level#*:}" "$?" "${level#*:}"
  done
done
rm $t/on-battery; echo 5 >$t/percent
karchy-battery-running-low; is "plugged in: never low" "$?" 1
touch $t/on-battery; rm $t/battery
karchy-battery-running-low; is "no battery that powers the machine: never low" "$?" 1
touch $t/battery
for level in 16:performance 15:power-saver 3:power-saver; do
  echo "${level%:*}" >$t/percent
  clear_log
  karchy-powerprofiles-set battery
  is "saver on, ${level%:*}% (warning at 15%)" "$(log)" "profile ${level#*:};"
done
echo 15.4 >$t/percent
clear_log; karchy-powerprofiles-set autodetect
is "the charge is rounded as the shell rounds it (15.4% is 15%)" "$(log)" "profile power-saver;"
clear_log; karchy-powerprofiles-set battery balanced
is "a profile picked by hand while low wins, and is remembered" "$(log)$(cat "$profiles_dir/battery")" "profile balanced;balanced"
power set profile.battery performance >/dev/null
power set battery.low 25 >/dev/null
echo 22 >$t/percent
clear_log; karchy-powerprofiles-set battery
is "the level follows battery.low" "$(log)" "profile power-saver;"
power set battery.low 15 >/dev/null
# The low warning turned off by hand: the critical one is the first.
jq '.battery.low = 0' "$HOME/.config/karchy/shell.json" >$t/edit && cp $t/edit "$HOME/.config/karchy/shell.json"
echo 10 >$t/percent; clear_log; karchy-powerprofiles-set battery
is "low warning off: 10% keeps the profile" "$(log)" "profile performance;"
echo 5 >$t/percent; clear_log; karchy-powerprofiles-set battery
is "low warning off: Power saver at the critical level" "$(log)" "profile power-saver;"
jq 'del(.battery.low)' "$HOME/.config/karchy/shell.json" >$t/edit && cp $t/edit "$HOME/.config/karchy/shell.json"
echo 10 >$t/percent
printf '%s\n' balanced performance >$t/profiles
clear_log; karchy-powerprofiles-set battery
is "no Power saver on this machine: the profile stays" "$(log)" "profile performance;"
printf '%s\n' power-saver balanced performance >$t/profiles
rm $t/on-battery
clear_log; karchy-powerprofiles-set ac
is "plugged in: never Power saver for the charge" "$(log)" "profile performance;"
touch $t/on-battery
# No screensaver on a low battery; as ever above the level and plugged in.
echo 15 >$t/percent; clear_log
karchy-launch-screensaver >/dev/null 2>&1; is "low battery: the screensaver does not start" "$? [$(log)]" "1 []"
karchy-launch-screensaver force >/dev/null 2>&1; is "…unless forced" "$(log)" "screensaver would start;"
echo 16 >$t/percent; clear_log
karchy-launch-screensaver >/dev/null 2>&1; is "on battery above the warning level: it starts" "$(log)" "screensaver would start;"
rm $t/on-battery; echo 5 >$t/percent; clear_log
karchy-launch-screensaver >/dev/null 2>&1; is "plugged in, however low: it starts" "$(log)" "screensaver would start;"
touch $t/on-battery
power set battery.saver off >/dev/null; clear_log
karchy-launch-screensaver >/dev/null 2>&1; is "low battery with Power saver turned off: still no screensaver" "$? [$(log)]" "1 []"
power set battery.saver on >/dev/null
mkdir -p "$HOME/.local/state/karchy/toggles"; touch "$HOME/.local/state/karchy/toggles/screensaver-off"
echo 80 >$t/percent; clear_log
karchy-launch-screensaver >/dev/null 2>&1; is "the screensaver-off toggle still stops it at any charge" "$? [$(log)]" "1 []"
karchy-launch-screensaver check >/dev/null 2>&1; is "…and check says so" "$?" "1"
rm "$HOME/.local/state/karchy/toggles/screensaver-off"
karchy-launch-screensaver check >/dev/null 2>&1; is "check: it would start, and nothing is shown" "$? [$(log)]" "0 []"
karchy-launch-screensaver >/dev/null 2>&1; is "it starts: exit 0 when the shell shows it" "$? $(log)" "0 screensaver would start;"
echo 10 >$t/percent
jq '.battery.low = 0 | .battery.critical = 0' "$HOME/.config/karchy/shell.json" >$t/edit && cp $t/edit "$HOME/.config/karchy/shell.json"
echo 1 >$t/percent
karchy-battery-running-low; is "both warnings off: never low" "$?" 1
jq 'del(.battery.low, .battery.critical)' "$HOME/.config/karchy/shell.json" >$t/edit && cp $t/edit "$HOME/.config/karchy/shell.json"
echo 10 >$t/percent
refused "battery.saver takes on or off" "It takes" set battery.saver maybe
rm $t/on-battery
echo 80 >$t/percent

# Hibernation while plugged in, through the root helper.
clear_log
power set hibernate.ac same >/dev/null
is "hibernate.ac same: the drop-in says so" "$(grep -v '^#' $sleep_file | tr '\n' ' ')" "[Sleep] HibernateOnACPower=yes "
is "hibernate.ac same: in effect, recorded, not foreign" "$(field '[.values["hibernate.ac"], .saved["hibernate.ac"], .foreign]')" '["same","same",[]]'
power set hibernateAfter 60 >/dev/null
is "with a delay: both lines" "$(grep -v '^#' $sleep_file | tr '\n' ' ')" "[Sleep] HibernateDelaySec=60min HibernateOnACPower=yes "
printf '[Sleep]\nHibernateOnACPower=no\n' >/etc/systemd/sleep.conf.d/90-mine.conf
is "a later drop-in decides: shown as it is, and named foreign" "$(field '[.values["hibernate.ac"], .foreign]')" '["never",["hibernate.ac"]]'
is "a later drop-in decides: the file is named" "$(field '.overrides.hibernation')" '["/etc/systemd/sleep.conf.d/90-mine.conf"]'
rm /etc/systemd/sleep.conf.d/90-mine.conf
power set hibernate.ac never >/dev/null
is "hibernate.ac never is karchy's default: only the delay is left" "$(grep -v '^#' $sleep_file | tr '\n' ' ')" "[Sleep] HibernateDelaySec=60min "
power set hibernateAfter 120 >/dev/null
is "back at the defaults: no drop-in, nothing recorded for it" "$([[ -e $sleep_file ]] && echo there)$(field '.saved | has("hibernateAfter") or has("hibernate.ac")')" false
refused "hibernate.ac takes never or same" "It takes" set hibernate.ac yes
helper=/usr/lib/karchy/power-settings
for wrong in "hibernate-on-ac=maybe" "hibernate-on-ac=" "hibernate-on-ac=yes hibernate-on-ac=no" "hibernate-on-ac=yes;id" \
  "lid-ac=sleep lid-battery=sleep lid-docked=sleep hibernate-after=60 hibernate-on-ac=yes extra=1"; do
  # shellcheck disable=SC2086 # several arguments on purpose
  $helper $wrong >/dev/null 2>$t/err; code=$?
  is "the helper refuses [$wrong]" "$code:$(ls /etc/systemd/sleep.conf.d 2>/dev/null)" "64:"
done
$helper hibernate-on-ac=no lid-ac=ignore
is "the helper writes what it is told" "$(grep -hv '^#' $sleep_file /etc/systemd/logind.conf.d/60-karchy-settings.conf | tr '\n' ' ')" \
  "[Sleep] HibernateOnACPower=no [Login] HandleLidSwitchExternalPower=ignore "
$helper
is "the helper with nothing to say removes both files" "$(ls /etc/systemd/sleep.conf.d /etc/systemd/logind.conf.d 2>/dev/null | grep -c conf$)" 0

# The critical battery: UPower's level and action, through the root helper.
upower_file=/etc/UPower/UPower.conf.d/60-karchy-settings.conf
upower_lines() { grep -v '^#' $upower_file 2>/dev/null | tr '\n' ' '; }
is "karchy-laptop's drop-in over UPower's own 2%: 3% and hibernate, no choice, nothing foreign" \
  "$(value criticalBattery.level) $(value criticalBattery.action) $(field '[(.saved | has("criticalBattery.level") or has("criticalBattery.action")), .foreign]')" '3 hibernate [false,[]]'
clear_log
power set criticalBattery.level 4 >/dev/null
is "criticalBattery.level 4: the three levels, descending, in UPower's drop-in" "$(upower_lines)" \
  "[UPower] UsePercentageForPolicy=true PercentageLow=15.0 PercentageCritical=5.0 PercentageAction=4.0 "
is "criticalBattery.level 4: in effect, recorded, not foreign" "$(field '[.values["criticalBattery.level"], .saved["criticalBattery.level"], .foreign]')" '[4,4,[]]'
is "…and UPower is started again to read it" "$(log)" "systemctl try-restart upower.service;"
clear_log
power set criticalBattery.level 4 >/dev/null
is "the same choice again: nothing written, UPower left running" "$(log)" ""
refused "criticalBattery.level at the last warning (5%) is refused" "before the last battery warning (5%)" set criticalBattery.level 5
refused "criticalBattery.level above it is refused" "before the last battery warning (5%)" set criticalBattery.level 7
is "…and nothing changed" "$(upower_lines)$(value criticalBattery.level)" \
  "[UPower] UsePercentageForPolicy=true PercentageLow=15.0 PercentageCritical=5.0 PercentageAction=4.0 4"
refused "the old name empty.level is no setting" "No setting" set empty.level 4
refused "nor empty.action" "No setting" set empty.action poweroff
is "status names neither" "$(field '.values | has("empty.level") or has("empty.action")')" false
for wrong in 1 21 0 x 3.5 "" 03; do refused "criticalBattery.level '$wrong' is refused" "It takes" set criticalBattery.level "$wrong"; done
refused "a second warning at the critical battery level is refused" "critical battery level (4%)" set battery.critical 4
refused "…and under it" "critical battery level (4%)" set battery.critical 3
power set battery.critical 10 >/dev/null
power set criticalBattery.level 7 >/dev/null
is "criticalBattery.level 7 under a warning at 10%: UPower's critical level moves above it" "$(upower_lines)" \
  "[UPower] UsePercentageForPolicy=true PercentageLow=15.0 PercentageCritical=8.0 PercentageAction=7.0 "
refused "the second warning can't then go to 7%" "critical battery level (7%)" set battery.critical 7
refused "…nor 5%" "critical battery level (7%)" set battery.critical 5
# The second warning turned off by hand: the first is the last.
jq '.battery.critical = 0' "$HOME/.config/karchy/shell.json" >$t/edit && cp $t/edit "$HOME/.config/karchy/shell.json"
refused "second warning off: the first can't go to the critical battery level" "critical battery level (7%)" set battery.low 7
power set criticalBattery.level 10 >/dev/null
is "second warning off: the critical battery level may go up to under the first (15%)" "$(value criticalBattery.level)" 10
refused "…but not to it" "before the last battery warning (15%)" set criticalBattery.level 15
jq '.battery.low = 0' "$HOME/.config/karchy/shell.json" >$t/edit && cp $t/edit "$HOME/.config/karchy/shell.json"
power set criticalBattery.level 20 >/dev/null
is "both warnings off: nothing to come before, up to the helper's 20%" "$(upower_lines)" \
  "[UPower] UsePercentageForPolicy=true PercentageLow=22.0 PercentageCritical=21.0 PercentageAction=20.0 "
jq 'del(.battery.low, .battery.critical)' "$HOME/.config/karchy/shell.json" >$t/edit && cp $t/edit "$HOME/.config/karchy/shell.json"
is "the warnings put back by hand at 15% and 5% under a level of 20%: shown as it is" "$(value criticalBattery.level)/$(value battery.critical)" 20/5
power set criticalBattery.level 3 >/dev/null
is "criticalBattery.level back at karchy's 3%: no drop-in, no record" "$([[ -e $upower_file ]] && echo there)$(field '.saved | has("criticalBattery.level")')" false

clear_log
power set criticalBattery.action poweroff >/dev/null
is "criticalBattery.action poweroff: written, in effect, recorded" "$(upower_lines)$(field '[.values["criticalBattery.action"], .saved["criticalBattery.action"], .foreign]')" \
  '[UPower] CriticalPowerAction=PowerOff ["poweroff","poweroff",[]]'
is "…and UPower is started again" "$(log)" "systemctl try-restart upower.service;"
power set criticalBattery.level 4 >/dev/null
is "level and action together" "$(upower_lines)" \
  "[UPower] UsePercentageForPolicy=true PercentageLow=15.0 PercentageCritical=5.0 PercentageAction=4.0 CriticalPowerAction=PowerOff "
power set lid.ac ignore >/dev/null
is "another system choice leaves UPower's file as it is" "$(upower_lines)" \
  "[UPower] UsePercentageForPolicy=true PercentageLow=15.0 PercentageCritical=5.0 PercentageAction=4.0 CriticalPowerAction=PowerOff "
power set lid.ac sleep >/dev/null
power set criticalBattery.level 3 >/dev/null
power set criticalBattery.action hibernate >/dev/null
is "criticalBattery.action hibernate is karchy's default: no drop-in, no record" "$([[ -e $upower_file ]] && echo there)$(field '.saved | has("criticalBattery.action")')" false
for wrong in suspend ignore sleep shutdown ""; do refused "criticalBattery.action '$wrong' is refused" "It takes" set criticalBattery.action "$wrong"; done

# What the running UPower says wins over what the files say.
echo HybridSleep >$t/critical-action
is "UPower answers something else: shown as it is, and named foreign" "$(field '[.values["criticalBattery.action"], .foreign]')" '["hybridsleep",["criticalBattery.action"]]'
echo Hibernate >$t/critical-action
is "UPower answers Hibernate: as chosen" "$(field '[.values["criticalBattery.action"], .foreign]')" '["hibernate",[]]'
rm $t/critical-action

# UPower's own rules for its files.
printf '[UPower]\nPercentageAction=4.7\n' >/etc/UPower/UPower.conf.d/90-mine.conf
is "a later drop-in decides, its fraction dropped as UPower drops it" "$(field '[.values["criticalBattery.level"], .foreign]')" '[4,[]]'
power set criticalBattery.level 2 >/dev/null
is "…also over a choice made here, which is then named foreign" "$(field '[.values["criticalBattery.level"], .saved["criticalBattery.level"], .foreign]')" '[4,2,["criticalBattery.level"]]'
mv /etc/UPower/UPower.conf.d/90-mine.conf /etc/UPower/UPower.conf.d/mine.conf
is "a drop-in UPower doesn't read (no two digits and a dash) changes nothing" "$(value criticalBattery.level)$(field .foreign)" '2[]'
power set criticalBattery.level 3 >/dev/null
mv /etc/UPower/UPower.conf.d/mine.conf /etc/UPower/UPower.conf.d/90-mine.conf
printf '[UPower]\nPercentageCritical=3.0\n' >/etc/UPower/UPower.conf.d/90-mine.conf
is "levels that don't descend: UPower's own 2%" "$(value criticalBattery.level)" 2
printf '[UPower]\nTimeAktion=1\nPercentageAction = 2.0 \n' >/etc/UPower/UPower.conf.d/90-mine.conf
is "spaces around the equals sign are read" "$(value criticalBattery.level)" 2
printf '[Other]\nPercentageAction=1.0\n' >/etc/UPower/UPower.conf.d/90-mine.conf
is "another group is not UPower's" "$(value criticalBattery.level)" 3
rm /etc/UPower/UPower.conf.d/90-mine.conf

# A machine that can't hibernate: UPower shuts it down, and that is the choice.
rm $t/hibernation
is "no hibernation: shuts down, by default" "$(field '[.values["criticalBattery.action"], (.saved | has("criticalBattery.action")), .foreign]')" '["poweroff",false,[]]'
refused "no hibernation: hibernate can't be chosen" "can't hibernate" set criticalBattery.action hibernate
power set criticalBattery.action poweroff >/dev/null
is "no hibernation: \"shut down\" is what it does already, so nothing is written" "$([[ -e $upower_file ]] && echo there)$(field '.saved | has("criticalBattery.action")')" false
$helper battery-action=hibernate >/dev/null 2>$t/err; code=$?
is "the helper refuses hibernate there too" "$code:$(ls /etc/UPower/UPower.conf.d | tr '\n' ' ')" "1:50-karchy-laptop.conf "
touch $t/hibernation

# ------------------------------------------------- the charge limit (D-285)
bat=/sys/class/power_supply/BAT0
record=/etc/karchy/charge-limit
charge_helper=/usr/lib/karchy/charge-limit
mkdir -p $bat /sys/class/power_supply/AC /sys/class/power_supply/hid-mouse-battery
echo Battery >$bat/type
echo 100 >$bat/charge_control_end_threshold
echo Mains >/sys/class/power_supply/AC/type
# A mouse's battery with a threshold of its own is not the computer's.
echo Battery >/sys/class/power_supply/hid-mouse-battery/type
echo Device >/sys/class/power_supply/hid-mouse-battery/scope
echo 100 >/sys/class/power_supply/hid-mouse-battery/charge_control_end_threshold
is "charge limit: the battery takes one, and charges to full" "$(field .chargeLimit) $(value chargeLimit) $(field '.saved | has("chargeLimit")')" "true 100 false"
power set chargeLimit 80 >/dev/null
is "chargeLimit 80: the battery stops at 80 and the computer keeps it" "$(cat $bat/charge_control_end_threshold) $(cat $record 2>/dev/null)" "80 80"
is "chargeLimit 80: in effect and counted as a choice, not in power.json" \
  "$(field '[.values.chargeLimit, .saved.chargeLimit]') $(jq -r '.settings | has("chargeLimit")' "$HOME/.config/karchy/power.json" 2>/dev/null || echo none)" "[80,80] false"
is "chargeLimit 80: the mouse's battery is left alone" "$(cat /sys/class/power_supply/hid-mouse-battery/charge_control_end_threshold)" 100
for wrong in 24 101 080 8 "80;x" "" full; do refused "chargeLimit '$wrong' is refused" "It takes" set chargeLimit "$wrong"; done
is "…and leaves the limit as it was" "$(cat $bat/charge_control_end_threshold) $(cat $record)" "80 80"
# The firmware puts its own back at power-on; boot and every wake set it again.
echo 100 >$bat/charge_control_end_threshold
$charge_helper apply
is "apply: the recorded limit back on the battery" "$(cat $bat/charge_control_end_threshold)" 80
clear_log
/usr/lib/systemd/system-sleep/karchy-charge-limit pre suspend
is "the wake hook does nothing on the way to sleep" "$(log)" ""
/usr/lib/systemd/system-sleep/karchy-charge-limit post suspend
is "the wake hook starts the unit after a wake" "$(log)" "systemctl --no-block start karchy-charge-limit.service;"
# A start threshold goes 5 under the end, in an order the driver accepts.
echo 0 >$bat/charge_control_start_threshold
echo "Standard [Custom] Long_Life" >$bat/charge_types
power set chargeLimit 60 >/dev/null
is "chargeLimit 60: start 55, end 60, and the thresholds made to count" \
  "$(cat $bat/charge_control_start_threshold) $(cat $bat/charge_control_end_threshold) $(cat $bat/charge_types)" "55 60 Custom"
power set chargeLimit 90 >/dev/null
is "chargeLimit 90: start 85, end 90" "$(cat $bat/charge_control_start_threshold) $(cat $bat/charge_control_end_threshold)" "85 90"
echo "[Custom] Standard Long_Life" >$bat/charge_types
power set chargeLimit 100 >/dev/null
is "chargeLimit 100: a full charge, the driver's default start, Standard, and no record" \
  "$(cat $bat/charge_control_start_threshold) $(cat $bat/charge_control_end_threshold) $(cat $bat/charge_types) $([[ -e $record ]] && echo record)" "0 100 Standard "
is "chargeLimit 100: nothing saved" "$(field '.saved | has("chargeLimit")')" false
clear_log
rm -f $bat/charge_control_end_threshold
$charge_helper apply
is "apply without a limit chosen touches nothing" "$(ls $bat | tr '\n' ' ')$(log)" "charge_control_start_threshold charge_types type "
echo 100 >$bat/charge_control_end_threshold
rm -f $bat/charge_control_start_threshold $bat/charge_types
# A limit set in the firmware is what the page shows.
echo 70 >$bat/charge_control_end_threshold
is "a limit set elsewhere is the one shown, and no choice of the page" "$(value chargeLimit) $(field '.saved | has("chargeLimit")')" "70 false"
echo 100 >$bat/charge_control_end_threshold

# The helper by itself refuses anything but its few words.
for wrong in "set" "set 24" "set 101" "set 80 80" "set ../x" "set 8e1" "apply now" "status x" "limit"; do
  # shellcheck disable=SC2086 # several arguments on purpose
  $charge_helper $wrong >/dev/null 2>$t/err; code=$?
  is "the charge helper refuses [$wrong]" "$code $(cat $bat/charge_control_end_threshold) $([[ -e $record ]] && echo record)" "64 100 "
done

# karchy-battery-status: UPower's lines name the levels of its own charge
# limit, which is off here, so they are not the battery's limit.
echo charging >$t/battery-state
is "battery status: no limit shown while the battery charges to full" "$(karchy-battery-status --shell | grep -c threshold)" 0
echo 80 >$bat/charge_control_end_threshold
is "battery status: the battery's own limit" "$(karchy-battery-status --shell | sed -n 's/^threshold\t//p')" "80%"
echo 100 >$bat/charge_control_end_threshold
touch $t/upower-limit-on
rm $bat/charge_control_end_threshold
is "battery status: UPower's levels while its own limit is on" "$(karchy-battery-status --shell | sed -n 's/^threshold\t//p')" "75-80%"
rm $t/upower-limit-on

# The charger is in when a supply that feeds the computer is online: a barrel
# charger is Mains; some firmware reports a USB-C charger as a USB supply and
# leaves Mains offline. Held at the limit is said only with the charger in.
supplies=/sys/class/power_supply
battery_state() { karchy-battery-status --shell | sed -n 's/^state\t//p'; }
echo 80 >$bat/charge_control_end_threshold
echo pending-charge >$t/battery-state
echo 0 >$supplies/AC/online
is "battery status: without a charger nothing is held at the limit" "$(battery_state)" pending-charge
echo 1 >$supplies/AC/online
is "battery status: on a barrel charger, held at the limit" "$(battery_state)" holding
echo 0 >$supplies/AC/online
mkdir $supplies/usb
echo USB >$supplies/usb/type
echo 1 >$supplies/usb/online
is "battery status: a USB-C charger is a charger, with Mains offline" "$(battery_state)" holding
echo USB_PD >$supplies/usb/type
echo 2 >$supplies/usb/online
is "battery status: so is one on a programmable supply (online 2)" "$(battery_state)" holding
echo Wireless >$supplies/usb/type
is "battery status: a wireless charger is online at 1 only" "$(battery_state)" pending-charge
echo 1 >$supplies/usb/online
is "battery status: a wireless charger is a charger" "$(battery_state)" holding
echo USB >$supplies/usb/type
echo Device >$supplies/usb/scope
is "battery status: a connected device's own supply is not the charger" "$(battery_state)" pending-charge
rm $supplies/usb/scope
# A USB supply online while the battery runs down is not what powers the
# computer: a battery at 100% is not called fully charged for it.
echo discharging >$t/battery-state
percent_before=$(cat $t/percent)
echo 100 >$t/percent
is "battery status: a USB supply doesn't make a battery running down fully charged" "$(karchy-battery-status | grep -c 'Fully charged')" 0
echo fully-charged >$t/battery-state
is "battery status: a full battery is fully charged" "$(karchy-battery-status | grep -c 'Fully charged')" 1
rm -r $supplies/usb $supplies/AC/online $bat/charge_control_end_threshold
echo "$percent_before" >$t/percent
echo charging >$t/battery-state

# Framework: the limit is in the embedded controller, through framework_tool.
echo Framework >/sys/class/dmi/id/sys_vendor
is "Framework: the battery takes a limit through its controller" "$(field .chargeLimit) $(value chargeLimit)" "true 100"
clear_log
power set chargeLimit 80 >/dev/null
is "Framework chargeLimit 80: the controller holds it and the computer keeps it" "$(cat $t/ec-limit) $(cat $record) $(value chargeLimit)" "80 80 80"
is "battery status: the limit chosen stands in for the controller's" "$(karchy-battery-status --shell | sed -n 's/^threshold\t//p')" "80%"
touch $t/ec-broken
refused "Framework: a controller that doesn't answer is said" "didn't take 70%" set chargeLimit 70
is "…and the limit stays as it was" "$(cat $t/ec-limit) $(cat $record) $(value chargeLimit)" "80 80 80"
rm $t/ec-broken
echo 100 >$t/ec-limit
$charge_helper apply
is "Framework apply: the controller gets the limit back after the BIOS" "$(cat $t/ec-limit)" 80
power set chargeLimit 100 >/dev/null
is "Framework chargeLimit 100: a full charge, no record" "$(cat $t/ec-limit) $([[ -e $record ]] && echo record)" "100 "
echo "Example Computer" >/sys/class/dmi/id/sys_vendor
echo 100 >$bat/charge_control_end_threshold
power set chargeLimit 85 >/dev/null


# The helper by itself.
for wrong in "battery-level=1" "battery-level=21" "battery-level=03" "battery-level=3.0" "battery-level=" "battery-level=5;id" \
  "battery-level=3 battery-level=4" "battery-action=suspend" "battery-action=ignore" "battery-action=Hibernate" \
  "battery-action=poweroff battery-action=poweroff" "battery-level=../x" \
  "lid-ac=sleep lid-battery=sleep lid-docked=sleep hibernate-after=60 hibernate-on-ac=yes battery-level=3 battery-action=poweroff extra=1"; do
  # shellcheck disable=SC2086 # several arguments on purpose
  $helper $wrong >/dev/null 2>$t/err; code=$?
  is "the helper refuses [$wrong]" "$code:$(ls /etc/UPower/UPower.conf.d | tr '\n' ' ')" "64:50-karchy-laptop.conf "
done
clear_log
$helper battery-level=2 battery-action=hibernate
is "the helper writes what it is told, in one file UPower will read" "$(ls /etc/UPower/UPower.conf.d | tr '\n' ' ')$(upower_lines)" \
  "50-karchy-laptop.conf 60-karchy-settings.conf [UPower] UsePercentageForPolicy=true PercentageLow=15.0 PercentageCritical=5.0 PercentageAction=2.0 CriticalPowerAction=Hibernate "
is "…owned as a config file should be, and UPower restarted once" "$(stat -c %a $upower_file) $(log)" "644 systemctl try-restart upower.service;"
$helper battery-level=14
is "the helper keeps the three levels descending at 14" "$(upower_lines)" \
  "[UPower] UsePercentageForPolicy=true PercentageLow=16.0 PercentageCritical=15.0 PercentageAction=14.0 "
clear_log
$helper
is "the helper with nothing to say removes its file and restarts UPower" "$(ls /etc/UPower/UPower.conf.d | tr '\n' ' ')$(log)" \
  "50-karchy-laptop.conf systemctl try-restart upower.service;"
clear_log
$helper lid-ac=ignore
is "a lid choice alone restarts nothing of UPower's" "$(log)" "systemctl kill --kill-whom=main --signal=HUP systemd-logind.service;"
$helper

# The lid on each source, as before these settings were added.
power set lid.ac ignore >/dev/null
is "lid.ac ignore: plugged in only, and not foreign" "$(value lid.battery)/$(value lid.ac) $(field .foreign)" "sleep/ignore []"
power set lid.ac sleep >/dev/null
is "lid.ac back to sleep: no drop-in left" "$(ls /etc/systemd/logind.conf.d 2>/dev/null | wc -l)" 0

# Back to karchy's defaults.
power set hibernate.ac same >/dev/null
power set battery.saver off >/dev/null
power set lock.battery 120 >/dev/null
power set screensaver.battery 300 >/dev/null
power set criticalBattery.level 4 >/dev/null
power set criticalBattery.action poweroff >/dev/null
power set dimBrightness 20 >/dev/null
is "before the reset: thirteen choices" "$(power status | jq -r '.saved | keys | join(" ")')" \
  "battery.saver brightness.battery chargeLimit criticalBattery.action criticalBattery.level dim.ac dimBrightness hibernate.ac keyboard.battery lock.battery profile.ac profile.battery screensaver.battery"
clear_log
power reset >/dev/null
is "reset: nothing saved" "$(field .saved)" '{}'
is "reset: the profiles are forgotten and Balanced runs" "$(ls "$profiles_dir" | wc -l)$(log | grep -o 'profile [a-z-]*;')" "0profile balanced;"
is "reset: shell.json holds none of it" "$(shell_json '[has("power"), has("battery"), has("idle")]')" '[false,false,false]'
is "reset: no drop-in, no record" "$([[ -e $sleep_file || -e $upower_file ]] && echo drop-in)$([[ -e $HOME/.config/karchy/power.json ]] && echo record)" ""
is "reset: the battery charges to full again" "$(cat $bat/charge_control_end_threshold) $([[ -e $record ]] && echo record)" "100 "
is "reset: UPower is started again without the choices" "$(log | grep -c 'try-restart upower')$(value criticalBattery.level)$(value criticalBattery.action)" "13hibernate"
is "reset: the defaults again" "$(value profile.ac) $(value brightness.battery) $(value battery.saver) $(value hibernate.ac) $(value lock.battery) $(value dim.ac) $(value screensaver.battery) $(value keyboard.battery) $(value dimBrightness)" \
  "balanced 0 on never 300 0 0 keep 10"

exit "$fails"
CASES

fails=0
unshare -rm bash -c "$inside" _ "$sandbox" "$root" bash "$sandbox/cases" || fails=1
((fails == 0)) && echo "settings-power: all as expected"
exit "$fails"
