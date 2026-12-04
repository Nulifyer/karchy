#!/bin/bash
# shellcheck disable=SC2016 # the stand-ins expand when they run
# Firmware updates in the update check (D-300), against a stand-in fwupdmgr
# whose get-updates output has the shape fwupd 2.1.10 prints (the device and
# release fields read from a real `fwupdmgr get-devices --json`; the devices
# and versions are made up): karchy-update-firmware-list's entries, nothing on
# a computer without updatable devices, fwupd's "nothing to do", a failure
# kept apart; karchy-update-check keeping the list in updates.json for the
# bar, and the last list when fwupd can't be asked; --firmware touching only
# that; and karchy-update-firmware's Update, Not now, Skip this version and
# Esc, with a stand-in gum and sudo.
# Usage: tests/update-firmware.sh [repo root]
set -uo pipefail
root=$(realpath "${1:-.}")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
pass=0 failures=0
check() { if [[ $2 == "$3" ]]; then pass=$((pass + 1)); else failures=$((failures + 1)); echo "FAIL: $1: got [$2] want [$3]"; fi; }

export FAKE=$tmp/fake XDG_STATE_HOME=$tmp/state TMPDIR=$tmp TZ=UTC
mkdir -p "$FAKE" "$tmp/bin"
stub() { printf '#!/bin/bash\n%s\n' "$2" >"$tmp/bin/$1"; chmod +x "$tmp/bin/$1"; }
# get-updates prints $FAKE/fwupd and exits with $FAKE/fwupd-rc; every call is logged.
stub fwupdmgr 'echo "fwupdmgr $*" >>"$FAKE/log"
case $1 in
  get-updates) [[ -e $FAKE/fwupd ]] && cat "$FAKE/fwupd"; exit "$(cat "$FAKE/fwupd-rc" 2>/dev/null || echo 0)" ;;
esac'
stub checkupdates 'exit 2'
stub paru 'exit 0'
stub pacman 'exit 0'
stub curl 'exit 7'
stub karchy-update-hold 'true'
stub karchy-update-notices 'true'
stub karchy-notification-send 'echo "send $*" >>"$FAKE/log"'
stub karchy-shell 'true'
stub karchy-cmd-missing 'exit 1'
stub sudo '[[ $1 == -v ]] && exit 0; echo "sudo $*" >>"$FAKE/log"; "$@"'
stub systemctl 'echo "systemctl $*" >>"$FAKE/log"'
# Each answer is the next line of $FAKE/answers; an empty line is Esc.
stub karchy-gum 'n=$(cat "$FAKE/asked" 2>/dev/null || echo 0); n=$((n + 1)); echo $n >"$FAKE/asked"
echo "gum $*" >>"$FAKE/log"
answer=$(sed -n "${n}p" "$FAKE/answers")
case $1 in
  confirm) [[ $answer == yes ]] ;;
  *) [[ -n $answer ]] || exit 130; echo "$answer" ;;
esac'
# The checkout's catalogs, whatever this machine runs.
export KARCHY_PATH=$root
export PATH="$tmp/bin:$root/bin:$PATH"
printf 'Server = https://example.org/repo-nightly\n# channel=nightly\n' >"$tmp/karchy-server"
printf 'VERSION=0.1.3\n' >"$tmp/installed"
export KARCHY_SERVER_CONF=$tmp/karchy-server KARCHY_RELEASE_FILE=$tmp/installed
state=$XDG_STATE_HOME/karchy/updates.json
skipped=$XDG_STATE_HOME/karchy/firmware-skipped

device() { # name id version flags releases...
  local name=$1 id=$2 version=$3 flags=$4
  shift 4
  printf '{"Name":"%s","DeviceId":"%s","Plugin":"uefi_capsule","Flags":[%s],"Vendor":"Framework","Version":"%s","VersionFormat":"triplet","Releases":[%s]}' \
    "$name" "$id" "$flags" "$version" "$(IFS=,; echo "$*")"
}
release() { # version name
  printf '{"AppstreamId":"work.frame.Laptop.Ryzen7040.BIOS.firmware","RemoteId":"lvfs","Name":"%s","Summary":"BIOS for the Framework Laptop 13","Version":"%s","Checksum":["eadea872bb9176564543e172660c832920d02a3f"],"Urgency":"high","Vendor":"Framework","Flags":["trusted-payload","trusted-metadata","is-upgrade"]}' "$2" "$1"
}
bios=$(device "System Firmware" 1a2b "3.17" '"internal","updatable","require-ac","needs-reboot"' \
  "$(release 3.20 "Laptop 13 AMD Ryzen 7040 BIOS")" "$(release 3.19 "Laptop 13 AMD Ryzen 7040 BIOS")")
dock=$(device "Hub" 9f8e "70.60" '"updatable","can-verify"' "$(release 70.61 "Genesys hub")")
updates() { printf '{"Devices":[%s]}\n' "$(IFS=,; echo "$*")" >"$FAKE/fwupd"; echo "${rc:-0}" >"$FAKE/fwupd-rc"; }
list() { "$root/bin/karchy-update-firmware-list" "$@"; }
reset() { : >"$FAKE/log"; rm -f "$FAKE/asked"; }

# No updatable device (a VM): what fwupd 2.1.10 prints there.
updates
check "none" "$(list)" "[]"
check "asks without the network" "$(grep -c -- '--no-metadata-check' "$FAKE/log")" "1"
check "nothing to do" "$(rc=2 updates; list)" "[]"
check "no fwupd" "$(env PATH="$tmp/none" /bin/bash "$root/bin/karchy-update-firmware-list")" "[]"
echo 1 >"$FAKE/fwupd-rc"
list >/dev/null
check "fwupd failing" "$?" "1"

# A BIOS and a hub: the newest release of each, and who needs a restart.
updates "$bios" "$dock"
check "entries" "$(list | jq -r '.[] | [.name, .id, .current, .version, .restart, .skipped] | @tsv')" \
  $'System Firmware\t1a2b\t3.17\t3.20\ttrue\tfalse\nHub\t9f8e\t70.60\t70.61\tfalse\tfalse'
check "release named" "$(list | jq -r '.[0].release')" "Laptop 13 AMD Ryzen 7040 BIOS"

# The background check keeps them for the bar, and announces nothing.
reset
"$root/bin/karchy-update-check" >/dev/null 2>&1
check "check keeps the list" "$(jq -r '[.firmware[].name] | join(",")' "$state")" "System Firmware,Hub"
check "not announced" "$(grep -c '^send' "$FAKE/log")" "0"
check "printed for the caller" "$("$root/bin/karchy-update-check" 2>/dev/null | jq -r '.firmware | length')" "2"
# fwupd can't be asked: the last list stays.
echo 1 >"$FAKE/fwupd-rc"
"$root/bin/karchy-update-check" >/dev/null 2>&1
check "failure keeps the list" "$(jq -r '.firmware | length' "$state")" "2"
# --firmware changes only the firmware.
updates "$dock"
jq '.packages = 7' "$state" >"$tmp/s" && mv "$tmp/s" "$state"
"$root/bin/karchy-update-check" --firmware
check "--firmware" "$(jq -r '[.packages, (.firmware | length)] | @tsv' "$state")" $'7\t1'
rm "$state"
"$root/bin/karchy-update-check" --firmware
check "--firmware with no state" "$(jq -c . "$state")" '{"firmware":[{"name":"Hub","id":"9f8e","current":"70.60","version":"70.61","release":"Genesys hub","summary":"BIOS for the Framework Laptop 13","restart":false,"skipped":false}]}'

# The terminal: skip the BIOS, update the hub.
updates "$bios" "$dock"
reset
printf 'Skip this version\nUpdate\n' >"$FAKE/answers"
"$root/bin/karchy-update-firmware" >"$tmp/out" 2>&1
check "skip and update ran" "$?" "0"
check "refreshed first" "$(grep -m1 '^fwupdmgr' "$FAKE/log")" "fwupdmgr refresh --force"
check "asked about each" "$(grep '^gum' "$FAKE/log")" $'gum choose --header Update System Firmware to 3.20? Update Not now Skip this version\ngum choose --header Update Hub to 70.61? Update Not now Skip this version'
check "only the hub installed" "$(grep '^sudo' "$FAKE/log")" "sudo fwupdmgr update 9f8e --no-reboot-check"
check "skip recorded" "$(cat "$skipped")" "1a2b 3.20"
check "no restart question for a hub" "$(grep -c 'gum confirm' "$FAKE/log")" "0"
# The skipped version leaves the bar and the window; the terminal still offers it.
check "skipped hidden" "$(list | jq -r '[.[].name] | join(",")')" "Hub"
check "--all keeps it" "$(list --all | jq -r '.[0] | [.name, .skipped] | @tsv')" $'System Firmware\ttrue'
check "state written after" "$(jq -r '[.firmware[].name] | join(",")' "$state")" "Hub"
# 3.21 arrives: shown again.
updates "$(device "System Firmware" 1a2b "3.17" '"internal","updatable","needs-reboot"' "$(release 3.21 BIOS)")"
check "a newer version shows" "$(list | jq -r '.[0].version')" "3.21"

# Updating the BIOS: one restart question at the end; Later restarts nothing.
updates "$bios"
reset
printf 'Update\n\n' >"$FAKE/answers"
"$root/bin/karchy-update-firmware" >"$tmp/out" 2>&1
check "bios updated" "$?|$(grep '^sudo' "$FAKE/log")" "0|sudo fwupdmgr update 1a2b --no-reboot-check"
check "skip forgotten once installed" "$(cat "$skipped")" ""
check "restart asked" "$(grep 'gum confirm' "$FAKE/log")" "gum confirm --affirmative Restart now --negative Later Restart to finish the firmware update?"
check "later" "$(grep -c '^systemctl' "$FAKE/log")|$(tail -n 1 "$tmp/out")" "0|The firmware update finishes at the next restart."
reset
printf 'Update\nyes\n' >"$FAKE/answers"
"$root/bin/karchy-update-firmware" >/dev/null 2>&1
check "restart now" "$(grep '^systemctl' "$FAKE/log")" "systemctl reboot"

# Not now, then Esc: nothing installed, the window closes (130).
updates "$bios" "$dock"
reset
printf 'Not now\n\n' >"$FAKE/answers"
"$root/bin/karchy-update-firmware" >/dev/null 2>&1
check "esc is a cancel" "$?|$(grep -c '^sudo' "$FAKE/log")" "130|0"
check "not now records nothing" "$(cat "$skipped")" ""

# Nothing to install.
updates
reset
: >"$FAKE/answers"
"$root/bin/karchy-update-firmware" >"$tmp/out" 2>&1
check "none to install" "$?|$(tail -n 1 "$tmp/out")" "0|No firmware updates for this computer."

echo "update-firmware: $pass passed, $failures failed"
((failures == 0))
