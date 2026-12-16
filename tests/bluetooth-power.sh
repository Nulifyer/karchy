#!/bin/bash
# karchy-bluetooth-power off against stand-in rfkill and bluetoothctl: it
# blocks the controllers' own switches (hci*) and leaves a laptop's platform
# Bluetooth switch alone, which would take the controller off the USB bus;
# with no controller switch listed it blocks the class, as before.
#   tests/bluetooth-power.sh [path to karchy-bluetooth-power]
set -u
P=$(realpath "${1:-$(dirname "$0")/../bin/karchy-bluetooth-power}")
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
fails=0
t() { local name=$1; shift; if "$@"; then echo "ok   $name"; else echo "FAIL $name"; fails=1; fi; }

mkdir "$T/bin"
# SWITCHES: the bluetooth switches as "<id> <device>" lines; every other call
# is a line in $LOG.
cat >"$T/bin/rfkill" <<'S'
#!/bin/bash
if [[ $* == "--raw --noheadings --output ID,DEVICE list bluetooth" ]]; then
  [[ -z ${SWITCHES:-} ]] || printf '%s\n' "$SWITCHES"
else
  echo "rfkill $*" >>"$LOG"
fi
S
# POWERED: what the one controller answers.
cat >"$T/bin/bluetoothctl" <<'S'
#!/bin/bash
case $1 in
  list) echo "Controller AA:BB:CC:DD:EE:FF computer [default]" ;;
  show) printf '\tPowered: %s\n' "${POWERED:-yes}" ;;
esac
S
chmod +x "$T/bin/"*
export LOG=$T/log PATH=$T/bin:$PATH
calls() { tr '\n' '|' <"$LOG"; }

: >"$LOG"
SWITCHES=$'0 tpacpi_bluetooth_sw\n3 hci0' "$P" off
t "off: the controller's switch is blocked, the platform switch is left alone" test "$(calls)" = "rfkill block 3|"

: >"$LOG"
SWITCHES=$'0 tpacpi_bluetooth_sw\n3 hci0\n7 hci1' "$P" toggle
t "toggle while on: every controller's switch" test "$(calls)" = "rfkill block 3 7|"

: >"$LOG"
SWITCHES='0 tpacpi_bluetooth_sw' "$P" off
t "off with no controller switch listed: the class" test "$(calls)" = "rfkill block bluetooth|"

: >"$LOG"
SWITCHES="" "$P" off
t "off with nothing listed: the class" test "$(calls)" = "rfkill block bluetooth|"

: >"$LOG"
SWITCHES=$'0 tpacpi_bluetooth_sw\n3 hci0' "$P" on
t "on: the whole class is unblocked, the platform switch with it" test "$(calls)" = "rfkill unblock bluetooth|"
exit "$fails"
