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
#   a MacBookPro12,1 unloads its Broadcom Wi-Fi driver around hibernation
#     (/usr/lib/karchy/wifi-hibernate)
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

# ------------------------------- a MacBookPro12,1's Wi-Fi around hibernation

helper=$root/system/hardware/wifi-hibernate
if ((EUID == 0)); then
  ok "(run as root: wifi-hibernate reads no stand-ins then, so its checks are left out)"
  exit $fails
fi
mac=$work/mac
mkdir -p "$mac"/{dmi,pci/0000:00:1c.0,pci/0000:03:00.0,units,cmd}
export KARCHY_WIFI_HIBERNATE_DMI=$mac/dmi KARCHY_WIFI_HIBERNATE_PCI=$mac/pci KARCHY_WIFI_HIBERNATE_MODULE=$mac/module \
  KARCHY_WIFI_HIBERNATE_UNITS=$mac/units KARCHY_WIFI_HIBERNATE_NOTE=$mac/note \
  KARCHY_WIFI_HIBERNATE_PATH=$mac/cmd:/usr/bin:/bin LOG=$mac/log
echo 0x8086 >"$mac/pci/0000:00:1c.0/vendor"; echo 0x9c90 >"$mac/pci/0000:00:1c.0/device"
wifi() { echo "$1" >"$mac/pci/0000:03:00.0/vendor"; echo "$2" >"$mac/pci/0000:03:00.0/device"; }
# modprobe: -r fails with UNLOAD=no; loginctl: one person at a seat, this one;
# setpriv: who the notice goes out as, and what runs.
cat >"$mac/cmd/modprobe" <<'STUB'
#!/bin/bash
echo "modprobe $*" >>"$LOG"
[[ $1 != -r || ${UNLOAD:-yes} == yes ]]
STUB
cat >"$mac/cmd/loginctl" <<STUB
#!/bin/bash
echo "  3 $(id -u) $(id -un) seat0 4242 user tty1 no -"
echo "  7 $(id -u) $(id -un) -     4243 user -    no -"
STUB
cat >"$mac/cmd/setpriv" <<'STUB'
#!/bin/bash
echo "setpriv $*" >>"$LOG"
STUB
cat >"$mac/cmd/systemctl" <<'STUB'
#!/bin/bash
echo "systemctl $*" >>"$LOG"
STUB
chmod 755 "$mac/cmd/"*
dropins() { (cd "$mac/units" && find . -type f | sort | tr '\n' ' '); }
run() { : >"$LOG"; "$helper" "$@" 2>/dev/null; echo "$? $(tr '\n' ';' <"$LOG")"; }
want_dropins="./systemd-hibernate.service.d/10-karchy-wifi.conf ./systemd-hybrid-sleep.service.d/10-karchy-wifi.conf ./systemd-suspend-then-hibernate.service.d/10-karchy-wifi.conf "

echo "MacBookPro11,1" >"$mac/dmi/product_name"; wifi 0x14e4 0x43ba
check "another MacBook Pro with the same Wi-Fi: no drop-in" "0 /" "$(run setup | cut -d' ' -f1) $(dropins)/"
echo "MacBookPro12,1" >"$mac/dmi/product_name"; wifi 0x14e4 0x43a0
check "a MacBookPro12,1 with another Wi-Fi: no drop-in" "0 /" "$(run setup | cut -d' ' -f1) $(dropins)/"
rm "$mac/dmi/product_name"
check "a computer that names no model: no drop-in" "0 /" "$(run setup | cut -d' ' -f1) $(dropins)/"
echo "MacBookPro12,1" >"$mac/dmi/product_name"; wifi 0x14e4 0x43ba
check "a MacBookPro12,1 with the BCM43602: a drop-in for each sleep that writes an image" \
  "0 $want_dropins" "$(run setup | cut -d' ' -f1) $(dropins)"
dropin=$mac/units/systemd-hibernate.service.d/10-karchy-wifi.conf
check "the drop-in unloads before the unit starts and loads after it stops" \
  "ExecStartPre=/usr/lib/karchy/wifi-hibernate pre ExecStopPost=/usr/lib/karchy/wifi-hibernate post TimeoutStopSec=30s " \
  "$(sed -n '/^\[Service\]/,$p' "$dropin" | grep -v '^\[' | tr '\n' ' ')"
before=$(cat "$mac"/units/*/*.conf | sha256sum)
check "run again it writes the same files" "0 $want_dropins $before" "$(run setup | cut -d' ' -f1) $(dropins) $(cat "$mac"/units/*/*.conf | sha256sum)"
check "the package installs the helper where the drop-in runs it" 1 \
  "$(grep -c 'hardware/wifi-hibernate "\$pkgdir/usr/lib/karchy/wifi-hibernate"' "$root/packaging/pkgbuilds/karchy-settings/PKGBUILD")"
if command -v systemd-analyze >/dev/null; then
  units=$work/verify
  mkdir -p "$units/systemd-hibernate.service.d"
  printf '[Service]\nType=oneshot\nExecStart=/usr/bin/true\n' >"$units/systemd-hibernate.service"
  # The helper is not installed here; the lines are read with a program that is.
  sed 's|/usr/lib/karchy/wifi-hibernate|/usr/bin/true|' "$dropin" >"$units/systemd-hibernate.service.d/10-karchy-wifi.conf"
  check "systemd reads the drop-in without a complaint" "" \
    "$(SYSTEMD_UNIT_PATH=$units systemd-analyze verify --man=no "$units/systemd-hibernate.service" 2>&1 | grep -v 'true is not' | grep -i 'karchy-wifi\|ExecStartPre\|ExecStopPost\|TimeoutStop')"
fi

check "Wi-Fi off (no driver loaded): nothing to unload, the sleep goes on" "0 " "$(run pre)"
check "…and nothing to load after it" "0 " "$(run post)"
mkdir "$mac/module"
check "the driver loaded: both modules are unloaded before the image is written" "0 modprobe -r brcmfmac_wcc brcmfmac;" "$(run pre)"
check "…and the driver is loaded again after the wake" "0 modprobe brcmfmac;" "$(run post)"
check "…once" "0 " "$(run post)"
out=$(UNLOAD=no run pre)
check "a driver that won't unload fails the unit, which cancels the sleep" 1 "${out%% *}"
check "…and the person at a seat is told once, as themselves" 1 "$(grep -c "^setpriv --reuid $(id -u) --regid $(id -g) --init-groups -- env -i " "$LOG")"
check "…with the packaged karchy and nothing of root's environment" 1 \
  "$(grep -c -- "-- env -i HOME=$(getent passwd "$(id -u)" | cut -d: -f6) USER=$(id -un) LOGNAME=$(id -un) PATH=/usr/bin XDG_RUNTIME_DIR=/run/user/$(id -u) KARCHY_PATH=/usr/share/karchy /usr/bin/bash -c karchy-notification-send " "$LOG")"
# What that person runs, with the checkout's catalog and a stand-in for the
# notification itself.
stub karchy-notification-send <<STUB
#!/bin/bash
printf '%s|' "\$@" >"$work/notice"
STUB
notice=$(sed -n "s/^NOTICE='\(.*\)'$/\1/p" "$helper")
bash -c "$notice"
check "…in karchy's words, as a notification that stays" \
  "-u|critical|-g|system.hibernate|The computer didn't hibernate|The Wi-Fi driver couldn't be unloaded, and this Mac can hang on waking with it loaded. Try again in a moment.|" \
  "$(cat "$work/notice" 2>/dev/null)"
check "…and nothing is loaded after a sleep that never started" "0 " "$(run post)"
check "anything else is refused" 64 "$("$helper" unload 2>/dev/null; echo $?)"
check "the installer runs the setup in the new system" 1 "$(grep -c 'in_target /usr/lib/karchy/wifi-hibernate setup' "$root/install/setup.sh")"
check "a computer installed before gets it from a migration" 1 \
  "$(grep -cx '/usr/lib/karchy/wifi-hibernate setup' "$root"/migrations/machine/*-macbook-wifi-hibernate.sh)"

exit $fails
