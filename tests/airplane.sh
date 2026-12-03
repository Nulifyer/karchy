#!/bin/bash
# karchy-airplane against a stand-in rfkill: turning airplane mode on blocks
# every radio, and turning it off brings back only the radios that were on
# (Bluetooth that was off stays off), or every radio when none was.
#   tests/airplane.sh [path to karchy-airplane]
set -u
P=$(realpath "${1:-$(dirname "$0")/../bin/karchy-airplane}")
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
fails=0
t() { local name=$1; shift; if "$@"; then echo "ok   $name"; else echo "FAIL $name"; fails=1; fi; }

mkdir "$T/bin"
# The radios are lines "<type> <soft>" in $RADIO_FILE.
cat >"$T/bin/rfkill" <<'S'
#!/bin/bash
case $1 in
  -J)
    jq -Rn '{rfkilldevices: [inputs | split(" ") | {type: .[0], soft: .[1], hard: "unblocked"}]}' "$RADIO_FILE" ;;
  block|unblock)
    state=blocked; [[ $1 == "unblock" ]] && state=unblocked
    while read -r type soft; do
      [[ $2 == "all" || $2 == "$type" ]] && soft=$state
      echo "$type $soft"
    done <"$RADIO_FILE" >"$RADIO_FILE.new"
    mv "$RADIO_FILE.new" "$RADIO_FILE" ;;
esac
S
for cmd in karchy-shell karchy-osd karchy-i18n; do printf '#!/bin/bash\nexit 0\n' >"$T/bin/$cmd"; done
chmod +x "$T/bin/"*
export RADIO_FILE=$T/radios PATH=$T/bin:$PATH XDG_STATE_HOME=$T/state

radios() { tr '\n' ',' <"$RADIO_FILE"; }

printf 'wlan unblocked\nbluetooth blocked\n' >"$RADIO_FILE"
"$P" on
t "on: every radio blocked" test "$(radios)" = "wlan blocked,bluetooth blocked,"
t "on: status says on" test "$("$P" status)" = on
"$P" on
"$P" off
t "off: Wi-Fi back on, Bluetooth that was off stays off" test "$(radios)" = "wlan unblocked,bluetooth blocked,"
t "off: status says off" test "$("$P" status)" = off

printf 'wlan blocked\nbluetooth blocked\n' >"$RADIO_FILE"
"$P" on
"$P" off
t "off after every radio was off: every radio on" test "$(radios)" = "wlan unblocked,bluetooth unblocked,"

printf 'wlan unblocked\nbluetooth unblocked\n' >"$RADIO_FILE"
"$P" toggle
t "toggle: on" test "$("$P" status)" = on
"$P" toggle
t "toggle: off, both radios back" test "$(radios)" = "wlan unblocked,bluetooth unblocked,"

: >"$RADIO_FILE"
t "no radios: status none" test "$("$P" status)" = none

exit "$fails"
