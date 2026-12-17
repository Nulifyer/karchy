#!/bin/bash
# What karchy does for one kind of hardware happens there and nowhere else.
# Each runs for real against a made-up computer: USB ids, DMI names, sysfs
# trees and stand-ins for the commands that would touch the kernel.
#   a FocalTech match-on-chip fingerprint reader is found (karchy-hw-fingerprint)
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

exit $fails
