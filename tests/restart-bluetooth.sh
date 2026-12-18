#!/bin/bash
# karchy-restart-bluetooth against stand-in systemctl, rfkill and bluetoothctl:
# it starts a stopped service, turns the adapter off and on, and ends with
# exit 0 when the radios are unblocked, or with exit 1 and one sentence when
# one is still blocked by a hardware switch.
#   tests/restart-bluetooth.sh [path to karchy-restart-bluetooth]
set -u
P=$(realpath "${1:-$(dirname "$0")/../bin/karchy-restart-bluetooth}")
root=$(cd "$(dirname "$0")/.." && pwd)
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
fails=0
t() { local name=$1; shift; if "$@"; then echo "ok   $name"; else echo "FAIL $name"; fails=1; fi; }

mkdir "$T/bin"
# ACTIVE: whether bluetooth.service runs. Each call is written to the log.
cat >"$T/bin/systemctl" <<'S'
#!/bin/bash
echo "systemctl $*" >>"$LOG"
[[ $* == "is-active --quiet bluetooth.service" ]] && exit $(( ACTIVE ? 0 : 3 ))
exit 0
S
printf '#!/bin/bash\necho "bluetoothctl $*" >>"$LOG"\n' >"$T/bin/bluetoothctl"
# HARD: each Bluetooth radio's hardware block, one per line, given only in
# the C locale, as the command has to read it.
cat >"$T/bin/rfkill" <<'S'
#!/bin/bash
case "$*" in
  "unblock bluetooth") echo "rfkill $*" >>"$LOG" ;;
  "list bluetooth") echo "1: hci0: Bluetooth" ;;
  "--raw --noheadings --output HARD list bluetooth") [[ ${LC_ALL:-} == "C" ]] && printf '%s\n' "$HARD" ;;
  *) exit 2 ;;
esac
S
chmod +x "$T/bin/"*
export PATH=$T/bin:$root/bin:$PATH KARCHY_PATH=$root LANG=C.UTF-8 LOG=$T/log

ACTIVE=1 HARD=unblocked "$P" >/dev/null 2>"$T/err"; rc=$?
t "unblocked radios: exit 0" test "$rc" = 0
t "and nothing on stderr" test ! -s "$T/err"
t "a running service is left running, and the adapter turned off and on" \
  test "$(cat "$T/log")" = $'systemctl is-active --quiet bluetooth.service\nrfkill unblock bluetooth\nbluetoothctl power off\nbluetoothctl power on'

: >"$T/log"
ACTIVE=0 HARD=unblocked "$P" >/dev/null 2>&1
t "a stopped service is started" grep -qx "systemctl start bluetooth.service" "$T/log"

ACTIVE=1 HARD=$'unblocked\nblocked' "$P" >/dev/null 2>"$T/err"; rc=$?
t "one radio still blocked by its switch: exit 1" test "$rc" = 1
t "and it says where to turn Bluetooth on" grep -q "wireless switch or key" "$T/err"
exit "$fails"
