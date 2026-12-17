#!/bin/bash
# What karchy does for one kind of hardware happens there and nowhere else.
# Each runs for real against a made-up computer: USB ids, DMI names, sysfs
# trees and stand-ins for the commands that would touch the kernel.
#   a FocalTech match-on-chip fingerprint reader is found (karchy-hw-fingerprint)
#   the Surface Pro 11's cycle count comes from its embedded controller's
#     file when the battery says 0 (karchy-battery-status; karchy-about's
#     share is in tests/about.sh)
#   a Razer laptop's keyboard takes the theme's color (karchy-hw-razer,
#     karchy-theme-set-keyboard-razer)
# Not covered: the hardware itself. No reader, battery, keyboard or Mac was
# there; what the kernel and the devices then do is theirs.
# Usage: tests/hardware.sh [checkout]   (default: this checkout)
root=${1:-$(cd "$(dirname "$0")/.." && pwd)}
fails=0
ok() { echo "ok   $1"; }
bad() { echo "FAIL $1"; fails=1; }
check() {
  local name=$1 want=$2 got=$3
  if [[ $got == "$want" ]]; then ok "$name"; else bad "$name: got [$got], want [$want]"; fi
}

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work"/{bin,home}
export PATH="$work/bin:$root/bin:/usr/bin:/bin" KARCHY_PATH=$root HOME=$work/home LANG=C.UTF-8
unset WAYLAND_DISPLAY DISPLAY HYPRLAND_INSTANCE_SIGNATURE DBUS_SESSION_BUS_ADDRESS XDG_RUNTIME_DIR XDG_CONFIG_HOME XDG_STATE_HOME
stub() { cat >"$work/bin/$1" && chmod 755 "$work/bin/$1"; }

# ------------------------------------------------- a FocalTech fingerprint reader

# usb <vendor> <product string> [driver of its one interface]
usb=$work/usb
usb() {
  rm -rf "$usb"
  mkdir -p "$usb/1-1/1-1:1.0" "$work/drivers/${3:-none}"
  echo "$1" >"$usb/1-1/idVendor"
  echo "$2" >"$usb/1-1/product"
  [[ -z ${3:-} ]] || ln -s "$work/drivers/$3" "$usb/1-1/1-1:1.0/driver"
}
reader() { KARCHY_USB_DEVICES_PATH=$usb karchy-hw-fingerprint && echo found || echo none; }

usb 2808 "FocalTech FT9365 ESS"
check "a FocalTech match-on-chip reader, which names no function, is found by its maker" found "$(reader)"
usb 2808 "FocalTech FT9365 ESS" usbfs
check "…also while fprintd holds it" found "$(reader)"
usb 2808 "FocalTech Touchpad" usbhid
check "a FocalTech touch device, which the kernel drives, is no reader" none "$(reader)"
usb 2809 "Some FT9365 ESS"
check "another maker's device with the same words is no reader" none "$(reader)"

# ------------------------------------------- the Surface Pro 11's cycle count

power=$work/power surface=$work/surface
mkdir -p "$power/BAT1" "$surface"
stub upower <<'STUB'
#!/bin/bash
case $1 in
  -e) echo /org/freedesktop/UPower/devices/battery_BAT1 ;;
  -i)
    cat <<EOF
  native-path:          BAT1
  power supply:         yes
  battery
    state:               discharging
    energy:              30.5 Wh
    energy-full:         61.0 Wh
    energy-rate:         12.2 W
    percentage:          50%
EOF
    ;;
esac
STUB
cycles() {
  KARCHY_POWER_SUPPLY_PATH=$power KARCHY_CHARGE_LIMIT_RECORD=$work/none KARCHY_SURFACE_BATTERY_DIR=$surface \
    karchy-battery-status --shell | sed -n 's/^cycles\t//p'
}
echo 0 >"$power/BAT1/cycle_count"
check "a battery that says 0 cycles, and no Surface: 0" 0 "$(cycles)"
echo 148 >"$surface/cycle-count"
check "the Surface's embedded controller counts for a battery that says 0" 148 "$(cycles)"
rm "$power/BAT1/cycle_count"
check "…and for one that says nothing" 148 "$(cycles)"
echo 212 >"$power/BAT1/cycle_count"
check "a count of the battery's own stands" 212 "$(cycles)"
echo 0 >"$power/BAT1/cycle_count"
echo unknown >"$surface/cycle-count"
check "a Surface count that is no number is left out" 0 "$(cycles)"

# ------------------------------------------------- a Razer laptop's keyboard

vendor=$work/sys_vendor kbd=$work/razerkbd
mkdir -p "$kbd/0003:1532:0270.0004" "$kbd/0003:1532:0270.0005" "$kbd/module" "$HOME/.local/state/karchy/current/theme"
export KARCHY_DMI_SYS_VENDOR_PATH=$vendor KARCHY_RAZER_KEYBOARDS_PATH=$kbd
static=$kbd/0003:1532:0270.0004/matrix_effect_static
# The second interface of the same keyboard has no lighting file.
theme_rgb=$HOME/.local/state/karchy/current/theme/keyboard.rgb
written() { od -An -tx1 "$static" | tr -d ' \n'; }
razer() { : >"$static"; karchy-theme-set-keyboard-razer; echo "$? $(written)"; }

echo Razer >"$vendor"
check "a computer made by Razer is a Razer laptop" yes "$(karchy-hw-razer && echo yes || echo no)"
echo '#1e90ff' >"$theme_rgb"
check "its keyboard takes the theme's color as three bytes: red, green, blue" "0 1e90ff" "$(razer)"
echo '000a00' >"$theme_rgb"
check "…a zero byte and a line-feed byte included" "0 000a00" "$(razer)"
echo 'blue' >"$theme_rgb"
check "a theme color that is no color writes nothing" "0 " "$(razer)"
echo '#1e90ff' >"$theme_rgb"
chmod a-w "$static"
if [[ -w $static ]]; then
  ok "(run as root: a lighting file that can't be written isn't tried here)"
else
  check "a person outside the openrazer group, who can't write it: nothing, and no error" "0 " \
    "$(karchy-theme-set-keyboard-razer 2>&1; echo "$? $(written)")"
fi
chmod u+w "$static"
rm "$theme_rgb"
check "a theme without a keyboard color writes nothing" "0 " "$(razer)"
echo '#1e90ff' >"$theme_rgb"
for other in "Framework" "Razer Inc" "ASUSTeK COMPUTER INC." ""; do
  echo "$other" >"$vendor"
  check "a computer made by [$other] is no Razer laptop" no "$(karchy-hw-razer && echo yes || echo no)"
done
echo "LENOVO" >"$vendor"
check "a Razer keyboard on another maker's computer keeps its lighting" "0 " "$(razer)"
rm "$vendor"
check "a computer that names no maker is no Razer laptop" no "$(karchy-hw-razer && echo yes || echo no)"
check "the theme's keyboard step runs the Razer one" 1 \
  "$(grep -cx 'karchy-theme-set-keyboard-razer' "$root/bin/karchy-theme-set-keyboard")"

exit $fails
