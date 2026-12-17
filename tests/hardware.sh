#!/bin/bash
# What karchy does for one kind of hardware happens there and nowhere else.
# Each runs for real against a made-up computer: USB ids, DMI names, sysfs
# trees and stand-ins for the commands that would touch the kernel.
#   a FocalTech match-on-chip fingerprint reader is found (karchy-hw-fingerprint)
#   the Surface Pro 11's cycle count comes from its embedded controller's
#     file when the battery says 0 (karchy-battery-status; karchy-about's
#     share is in tests/about.sh)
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

exit $fails
