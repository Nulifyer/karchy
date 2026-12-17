#!/bin/bash
# karchy-network-band against stand-in nmcli, iw and busctl: a band is pinned
# and taken off through wpa_supplicant, and refused, with nothing written,
# while iwd holds the connection or when that can't be read. Automatic is
# never refused, so a pin saved earlier can be taken off. The same for a saved
# network that is not in use (karchy-network-profile set <uuid> band), where
# NetworkManager's own setting says whether iwd will run it.
#   tests/network-band.sh [path to karchy-network-band]
set -u
P=$(realpath "${1:-$(dirname "$0")/../bin/karchy-network-band}")
root=$(cd "$(dirname "$0")/.." && pwd)
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
fails=0
t() { local name=$1; shift; if "$@"; then echo "ok   $name"; else echo "FAIL $name"; fails=1; fi; }

mkdir "$T/bin"
# The connected network "Home" on wlan0, at 5 GHz, answering on 2.4 and 5 GHz.
# The saved band is the file $T/pin; every change is a line in $T/log.
cat >"$T/bin/nmcli" <<S
#!/bin/bash
pin=$T/pin log=$T/log
S
cat >>"$T/bin/nmcli" <<'S'
case " $* " in
  *" DEVICE,TYPE,STATE device status "*) echo "wlan0:wifi:connected"; echo "wlan1:wifi:disconnected" ;;
  *" GENERAL.CONNECTION device show wlan0 "*) echo "Home" ;;
  *" 802-11-wireless.band connection show Home "*) cat "$pin" 2>/dev/null ;;
  *" FREQ,SSID dev wifi list "*) printf '2437 MHz:Home\n5180 MHz:Home\n5955 MHz:Other\n' ;;
  " connection modify Home 802-11-wireless.band "*) echo "$*" >>"$log"; printf '%s' "$5" >"$pin" ;;
  " connection up Home ") echo "$*" >>"$log" ;;
esac
exit 0
S
printf '#!/bin/bash\nprintf "Connected to aa:bb:cc:dd:ee:ff (on wlan0)\\n\\tSSID: Home\\n\\tfreq: 5180.0\\n"\n' >"$T/bin/iw"
# IWD: unset, iwd isn't running; "here", it holds wlan0's connection; "other",
# it runs and holds wlan1's while wlan0 is idle in it; "unreadable", it runs
# and doesn't answer.
cat >"$T/bin/busctl" <<'S'
#!/bin/bash
while [[ ${1:-} == --* ]]; do shift; done
case "$*" in
  "call org.freedesktop.DBus /org/freedesktop/DBus org.freedesktop.DBus NameHasOwner s net.connman.iwd")
    if [[ -z ${IWD:-} ]]; then echo "b false"; else echo "b true"; fi
    ;;
  "call net.connman.iwd / org.freedesktop.DBus.ObjectManager GetManagedObjects")
    case ${IWD:-} in
      here) connected=wlan0 idle=wlan1 ;;
      other) connected=wlan1 idle=wlan0 ;;
      *) exit 1 ;;
    esac
    printf '{"type":"a{oa{sa{sv}}}","data":[{
      "/net/connman/iwd/0/1":{
        "net.connman.iwd.Device":{"Name":{"type":"s","data":"%s"}},
        "net.connman.iwd.Station":{"ConnectedNetwork":{"type":"o","data":"/net/connman/iwd/0/1/486f6d65_psk"}}
      },
      "/net/connman/iwd/1/2":{
        "net.connman.iwd.Device":{"Name":{"type":"s","data":"%s"}},
        "net.connman.iwd.Station":{"State":{"type":"s","data":"disconnected"}}
      }
    }]}\n' "$connected" "$idle"
    ;;
  *) exit 2 ;;
esac
S
chmod +x "$T/bin/"*
export PATH=$T/bin:$root/bin:$PATH KARCHY_PATH=$root LANG=C.UTF-8
unset IWD
band() { "$P" "$@"; }
reset() { : >"$T/pin"; : >"$T/log"; }

reset
t "the status lists the bands the network answers on" test "$(band | tr '\n\t' '| ')" = "band 5|available 2.4 5|selected auto|"

band 2.4 2>"$T/err"; rc=$?
t "wpa_supplicant: a band is pinned and the network reconnected" \
  test "$rc:$(cat "$T/pin"):$(grep -c 'connection up Home' "$T/log")" = "0:bg:1"
t "a band the network doesn't answer on is refused" bash -c '! "$0" 6 2>/dev/null' "$P"

reset
out=$(IWD=here band 5 2>&1); rc=$?
t "iwd holds the connection: a pin is refused" test "$rc" = 1
t "the refusal says iwd chooses the band" grep -q "iwd runs it and chooses the band itself" <<<"$out"
t "nothing is written and the connection is left alone" test ! -s "$T/log"

printf 'a' >"$T/pin"; : >"$T/log"
IWD=here band auto 2>"$T/err"; rc=$?
t "iwd: Automatic still takes a saved pin off" test "$rc:$(cat "$T/pin")" = "0:"

reset
IWD=other band 5 2>"$T/err"; rc=$?
t "iwd runs but holds another device's connection: the pin is saved" test "$rc:$(cat "$T/pin")" = "0:a"

reset
out=$(IWD=unreadable band 5 2>&1); rc=$?
t "iwd runs and can't be read: refused, nothing written" \
  test "$rc:$(wc -c <"$T/log")" = "1:0"
t "the refusal says the band is unchanged" grep -q "the band is unchanged" <<<"$out"

# --- a saved network that is not in use (karchy-network-profile) ---
# Nothing live to ask, so NetworkManager's setting says who will run it:
# BACKEND is what its configuration has for wifi.backend.
uuid=11111111-2222-3333-4444-555555555555
cat >"$T/bin/nmcli" <<S
#!/bin/bash
log=$T/log
S
cat >>"$T/bin/nmcli" <<'S'
case " $* " in
  *" connection.type connection show uuid "*) echo "802-11-wireless" ;;
  *" UUID,DEVICE connection show --active "*) ;;
  " connection modify uuid "*) echo "$*" >>"$log" ;;
esac
exit 0
S
cat >"$T/bin/NetworkManager" <<'S'
#!/bin/bash
printf '[main]\nconfigure-and-quit=no\n\n[device]\n'
if [[ -n ${BACKEND:-} ]]; then echo "wifi.backend=$BACKEND"; else echo "# wifi.backend=wpa_supplicant"; fi
printf '\n[connection]\nwifi.powersave=2\n'
S
chmod +x "$T/bin/"*
profile() { "$(dirname "$P")/karchy-network-profile" set "$uuid" band "$@"; }

: >"$T/log"
profile 5 2>"$T/err"; rc=$?
t "a saved network, wpa_supplicant: a band is pinned" \
  test "$rc:$(cat "$T/log")" = "0:connection modify uuid $uuid 802-11-wireless.band a"

: >"$T/log"
out=$(BACKEND=iwd profile 5 2>&1); rc=$?
t "a saved network, NetworkManager set to iwd: a pin is refused" test "$rc" = 1
t "the refusal says iwd chooses the band" grep -q "iwd runs it and chooses the band itself" <<<"$out"
t "nothing is written" test ! -s "$T/log"

: >"$T/log"
BACKEND=iwd profile auto 2>"$T/err"; rc=$?
t "a saved network, iwd: Automatic still takes a saved pin off" \
  test "$rc:$(cat "$T/log")" = "0:connection modify uuid $uuid 802-11-wireless.band "
exit "$fails"
