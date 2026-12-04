#!/bin/bash
# karchy-bluetooth-device connect against a stand-in bluetoothctl: a connect
# doesn't trust the device again (trust is its "Connect automatically"), and
# a connect that fails exits 2 with one sentence instead of passing as done.
#   tests/bluetooth-device.sh [path to karchy-bluetooth-device]
set -u
P=$(realpath "${1:-$(dirname "$0")/../bin/karchy-bluetooth-device}")
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
fails=0
t() { local name=$1; shift; if "$@"; then echo "ok   $name"; else echo "FAIL $name"; fails=1; fi; }

mkdir "$T/bin"
cat >"$T/bin/bluetoothctl" <<'S'
#!/bin/bash
echo "bluetoothctl $*" >>"$LOG"
case $1 in
  show) echo "	Powered: yes" ;;
  connect) exit "${FAKE_CONNECT_RC:-0}" ;;
esac
exit 0
S
chmod +x "$T/bin/bluetoothctl"
export LOG=$T/log PATH=$T/bin:$(realpath "$(dirname "$0")/../bin"):$PATH

: >"$LOG"
err=$("$P" connect AA:BB:CC:DD:EE:FF 2>&1); rc=$?
t "connect: exit 0 when the device connects" test "$rc" = 0
t "connect: the device isn't trusted again" bash -c '! grep -q trust "$0"' "$LOG"

: >"$LOG"
err=$(FAKE_CONNECT_RC=1 "$P" connect AA:BB:CC:DD:EE:FF 2>&1); rc=$?
t "connect fails: exit 2 and one sentence" test "$rc:$err" = "2:Didn't connect. Check that it's on and in range."

exit "$fails"
