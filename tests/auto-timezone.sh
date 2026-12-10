#!/bin/bash
# "Set time zone automatically" (D-219): the root helper
# system/datetime/auto-timezone, karchy-settings-datetime's side of it, the
# NetworkManager dispatcher hook, and the Wi-Fi country that follows it but
# not a VPN (D-233: system/wifi/wifi-regdomain, karchy-network-country).
# Usage: tests/auto-timezone.sh
#
# Runs as an ordinary user and changes nothing on the machine: everything
# happens in a user namespace where this user plays root, with a made-up
# /etc/karchy, /run and /var/lib, the checkout's helpers in /usr/lib/karchy,
# and made-up programs over the ones that reach the network or the system:
#   tzupdate     prints what /run/t/answer holds (nothing: no answer) and
#                records how it was run
#   setpriv      runs the command as it is (this user is root here)
#   timedatectl  the time zone is the file /run/t/zone; `set-timezone` writes it
#   nmcli        the connectivity is /run/t/connectivity, the types of the
#                active connections /run/t/active
#   iw           `reg set` is recorded, `reg get` answers /run/t/reg
#   systemctl, karchy-shell, karchy-bar, logger
#                recorded, answer nothing
#   pkexec       runs the helper as it is
# shellcheck disable=SC2016 # the quoted scripts are for the inner shells
set -u
root=$(cd "$(dirname "$0")/.." && pwd)
for needed in jq unshare; do
  command -v "$needed" >/dev/null || { echo "auto-timezone: $needed is needed"; exit 2; }
done

sandbox=$(mktemp -d)
trap 'chmod -R u+rwx "$sandbox" 2>/dev/null; rm -rf "$sandbox"' EXIT
mkdir -p "$sandbox"/{etc.up,etc.work,bin.up,bin.work,lib.up/karchy,lib.work}
install -m755 "$root/system/datetime/auto-timezone" "$sandbox/lib.up/karchy/auto-timezone"
install -m755 "$root/system/wifi/wifi-regdomain" "$sandbox/lib.up/karchy/wifi-regdomain"
install -m755 "$root/system/NetworkManager/dispatcher.d/92-karchy-auto-timezone" "$sandbox/hook"

stub() { cat >"$sandbox/bin.up/$1" && chmod 755 "$sandbox/bin.up/$1"; }
stub nmcli <<'STUB'
#!/bin/bash
[[ "$*" == "-t -f CONNECTIVITY general" ]] && cat /run/t/connectivity 2>/dev/null
[[ "$*" == "-t -f TYPE connection show --active" ]] && cat /run/t/active 2>/dev/null
exit 0
STUB
stub iw <<'STUB'
#!/bin/bash
[[ $1 == reg && $2 == set ]] && echo "iw reg set $3" >>/run/t/log
[[ $1 == reg && $2 == get ]] && printf 'global\ncountry %s: DFS-ETSI\n' "$(cat /run/t/reg 2>/dev/null || echo 00)"
exit 0
STUB
stub logger <<'STUB'
#!/bin/bash
exit 0
STUB
stub tzupdate <<'STUB'
#!/bin/bash
echo "tzupdate $*" >>/run/t/log
cat /run/t/answer 2>/dev/null
STUB
stub setpriv <<'STUB'
#!/bin/bash
options=()
while [[ $1 == --* ]]; do options+=("$1"); shift; done
echo "setpriv ${options[*]}" >>/run/t/log
exec "$@"
STUB
stub timedatectl <<'STUB'
#!/bin/bash
case $1 in
  show) cat /run/t/zone ;;
  list-timezones) printf '%s\n' America/New_York Asia/Tokyo Europe/Berlin Europe/Lisbon UTC ;;
  set-timezone)
    [[ $2 == -- ]] && shift
    [[ -e /run/t/refuse ]] && exit 1
    echo "$2" >/run/t/zone
    echo "set-timezone $2" >>/run/t/log ;;
esac
STUB
for name in systemctl karchy-shell; do
  stub "$name" <<STUB
#!/bin/bash
echo "$name \$*" >>/run/t/log
STUB
done
stub karchy-bar <<'STUB'
#!/bin/bash
[[ $1 == position ]] && echo top
[[ $1 == get ]] && echo "dddd HH:mm"
exit 0
STUB
stub pkexec <<'STUB'
#!/bin/bash
[[ -e /run/t/dismiss ]] && exit 126
exec "$@"
STUB

inside='
  sandbox=$1; shift
  mount -t overlay overlay -o "lowerdir=/etc,upperdir=$sandbox/etc.up,workdir=$sandbox/etc.work" /etc &&
    mount -t overlay overlay -o "lowerdir=/usr/bin,upperdir=$sandbox/bin.up,workdir=$sandbox/bin.work" /usr/bin &&
    mount -t overlay overlay -o "lowerdir=/usr/lib,upperdir=$sandbox/lib.up,workdir=$sandbox/lib.work" /usr/lib &&
    mount -t tmpfs tmpfs /run && mount -t tmpfs tmpfs /var/lib || exit 90
  mkdir -p /run/t
  # A karchy computer has these, owned by the real root, not this one:
  # an empty folder over each, as a runner has none.
  for d in /etc/karchy; do if [[ -d $d ]]; then mount -t tmpfs tmpfs "$d" || exit 90; fi; done
  checkout=$1; shift
  export KARCHY_PATH=$checkout PATH=$checkout/bin:/usr/bin HOOK=$sandbox/hook
  exec "$@"'
if ! unshare -rm bash -c "$inside" _ "$sandbox" "$root" true 2>/dev/null; then
  echo "skip auto-timezone (no user namespace with an overlay here)"
  # A check that didn't run must not pass where nobody reads the output.
  [[ -z ${CI:-} ]] || exit 1
  exit 0
fi

cat >"$sandbox/cases" <<'CASES'
set -u
t=/run/t
fails=0
ok() { echo "ok   $1"; }
bad() { echo "FAIL $1"; fails=1; }
# is <name> <got> <want>
is() { if [[ $2 == "$3" ]]; then ok "$1"; else bad "$1: got [$2], want [$3]"; fi; }
helper=/usr/lib/karchy/auto-timezone
datetime() { karchy-settings-datetime "$@" 2>$t/err; }
field() { datetime status | jq -c "$1"; }
log() { [[ -e $t/log ]] && tr '\n' ';' <$t/log; }
clear_log() { rm -f $t/log; }
zone() { cat $t/zone; }

echo America/New_York >$t/zone

# Off until someone turns it on, and off does nothing.
is "off on a new computer" "$($helper status)" "off"
is "status says off" "$(field '[.autoTimezone, .autoTimezoneFailed, .timezone]')" '[false,false,"America/New_York"]'
echo Europe/Berlin >$t/answer
$helper update
is "a lookup while off asks nobody" "$(log)" ""
is "...and changes nothing" "$(zone)" "America/New_York"

# Turned on: kept in /etc/karchy, looked up once, now.
is "turning on prints the new status" "$(datetime auto-timezone on | jq -c '[.autoTimezone, .autoTimezoneFailed, .timezone]')" '[true,false,"Europe/Berlin"]'
[[ -f /etc/karchy/auto-timezone && ! -s /etc/karchy/auto-timezone ]] && ok "the choice is an empty file in /etc/karchy" || bad "the choice's file"
is "its mode" "$(stat -c %a /etc/karchy/auto-timezone)" "644"
is "the lookup runs as nobody, with a short timeout" "$(sed -n 1,2p $t/log | tr '\n' ';')" \
  "setpriv --reuid=nobody --regid=nobody --clear-groups --no-new-privs;tzupdate --print-only --timeout 5;"
case "$(log)" in
  *"set-timezone Europe/Berlin;systemctl start --no-block karchy-wifi-regdomain.service;"*) ok "the time zone is set and the Wi-Fi country follows" ;;
  *) bad "setting the zone: $(log)" ;;
esac
is "the result is kept" "$(cat /run/karchy/auto-timezone)" "ok Europe/Berlin"
is "the helper's status" "$($helper status | tr '\n' ' ')" "on ok Europe/Berlin "

# The same answer again sets nothing.
clear_log
$helper update
case "$(log)" in *set-timezone*) bad "an unchanged zone was set again" ;; *) ok "an unchanged zone is left alone" ;; esac

# A network change: another place.
echo Asia/Tokyo >$t/answer
$helper update
is "a new place's time zone" "$(zone)" "Asia/Tokyo"

# No answer (no internet, the VPN's kill switch closed): nothing changes,
# and the page can say so.
: >$t/answer
$helper update; is "no answer exits 0" "$?" "0"
is "no answer keeps the time zone" "$(zone)" "Asia/Tokyo"
is "status says the lookup failed" "$(field '[.autoTimezone, .autoTimezoneFailed]')" '[true,true]'

# Answers that aren't a time zone count as none.
for answer in "../../etc/passwd" "Europe/Nowhere" "-x" "Europe/Berlin; reboot" "posix/../../../etc/shadow" "$(printf 'A%.0s' {1..70})"; do
  echo "$answer" >$t/answer
  clear_log
  $helper update
  case "$(log)" in *set-timezone*) bad "took [$answer]" ;; *) ok "refuses [${answer:0:30}]" ;; esac
  is "...as a failed lookup" "$(cat /run/karchy/auto-timezone)" "failed"
done
is "the time zone after them" "$(zone)" "Asia/Tokyo"

# timedated refusing is a failed lookup too.
echo Europe/Lisbon >$t/answer; touch $t/refuse
$helper update
is "a refused change is recorded as failed" "$(cat /run/karchy/auto-timezone)" "failed"
rm $t/refuse
$helper update
is "the next lookup puts it right" "$(zone) $(cat /run/karchy/auto-timezone)" "Europe/Lisbon ok Europe/Lisbon"

# The Wi-Fi country (D-233) follows the place the last lookup without a VPN
# found; through a VPN the time zone is the server's and the country stays.
wifi() { clear_log; /usr/lib/karchy/wifi-regdomain >/dev/null 2>&1; log; }
kept() { cat /var/lib/karchy/auto-timezone-local; }
country() { karchy-network-country status --json | jq -r '.timezone.code'; }
printf '802-11-wireless\n' >$t/active
is "the place the Wi-Fi country follows" "$(kept)" "Europe/Lisbon"
is "...its mode" "$(stat -c %a /var/lib/karchy/auto-timezone-local)" "644"
is "wifi-regdomain sets that place's country" "$(wifi)" "iw reg set PT;"
printf '802-11-wireless\nwireguard\n' >$t/active
echo America/New_York >$t/answer
clear_log
$helper update
is "through a VPN the time zone is the server's" "$(zone)" "America/New_York"
is "...the Wi-Fi country's place stays" "$(kept)" "Europe/Lisbon"
is "...the country is applied again, unchanged" "$(log | grep -o 'systemctl start --no-block karchy-wifi-regdomain.service;')" "systemctl start --no-block karchy-wifi-regdomain.service;"
is "...and wifi-regdomain keeps it" "$(wifi)" "iw reg set PT;"
is "...as Settings › Network shows it" "$(country)" "PT"
printf '802-11-wireless\nvpn\n' >$t/active
echo Asia/Tokyo >$t/answer
$helper update
is "another kind of VPN: the time zone moves" "$(zone)" "Asia/Tokyo"
is "...the Wi-Fi country's place doesn't" "$(kept)" "Europe/Lisbon"
printf '802-11-wireless\n' >$t/active
echo Europe/Berlin >$t/answer
clear_log
$helper update
is "the VPN disconnected: the place follows again" "$(zone) $(kept)" "Europe/Berlin Europe/Berlin"
case "$(log)" in *"systemctl start --no-block karchy-wifi-regdomain.service;"*) ok "...and the country is applied" ;; *) bad "no country after the VPN: $(log)" ;; esac
is "...as DE" "$(wifi)" "iw reg set DE;"
is "...as Settings › Network shows it" "$(country)" "DE"
# A country set in Settings › Network › Advanced comes first.
echo COUNTRY=FR >/etc/karchy/wifi-country
is "a country set by hand comes first" "$(wifi)" "iw reg set FR;"
echo COUNTRY=fr1 >/etc/karchy/wifi-country
is "...and only a country code reaches iw" "$(wifi)" ""
rm /etc/karchy/wifi-country
# A kept place that isn't a time zone counts as none.
echo ../../../etc/passwd >/var/lib/karchy/auto-timezone-local
is "a broken kept place: the time zone instead" "$(wifi)" "iw reg set DE;"
echo Europe/Lisbon >$t/answer
$helper update
is "the next lookup keeps the place again" "$(zone) $(kept)" "Europe/Lisbon Europe/Lisbon"

# While on, a time zone isn't chosen by hand.
datetime timezone Europe/Berlin >/dev/null; is "choosing a time zone is refused while on" "$?" "1"
is "...with what to do" "$(cat $t/err)" "The time zone is set automatically. To choose one, turn that off: karchy-settings-datetime auto-timezone off"
is "...and the time zone stays" "$(zone)" "Europe/Lisbon"

# The dispatcher hook: only while on, only with the internet reached, only
# for links that lead there.
# NetworkManager sets CONNECTIVITY_STATE only for connectivity-change; the
# other events find it with nmcli.
hook() {
  clear_log
  if [[ $3 == connectivity-change ]]; then
    CONNECTIVITY_STATE=$1 "$HOOK" "$2" "$3"
  else
    echo "${1,,}" >/run/t/connectivity
    env -u CONNECTIVITY_STATE "$HOOK" "$2" "$3"
  fi
  log
}
restart="systemctl restart --no-block karchy-auto-timezone.service;"
is "hook: a network came up" "$(hook FULL wlan0 up)" "$restart"
is "hook: connectivity reached" "$(hook FULL "" connectivity-change)" "$restart"
is "hook: the VPN's tunnel came up" "$(hook FULL wgclient up)" "$restart"
is "hook: the VPN's tunnel went down" "$(hook FULL wgclient down)" "$restart"
is "hook: another kind of VPN" "$(hook FULL tun0 vpn-up)" "$restart"
is "hook: no internet" "$(hook LIMITED wlan0 up)" ""
is "hook: a sign-in page" "$(hook PORTAL "" connectivity-change)" ""
is "hook: an address renewed" "$(hook FULL wlan0 dhcp4-change)" ""
is "hook: a container's bridge" "$(hook FULL podman0 up)" ""
is "hook: a container's link" "$(hook FULL veth1a2b up)" ""
is "hook: a virtual machine's bridge" "$(hook FULL virbr0 up)" ""

# A dismissed password dialog changes nothing.
touch $t/dismiss
datetime auto-timezone off >/dev/null; is "a dismissed dialog exits 1" "$?" "1"
is "...as Canceled." "$(cat $t/err)" "Canceled."
is "...and it stays on" "$(field .autoTimezone)" "true"
rm $t/dismiss

# Turned off: the choice is gone, a waiting lookup is called off, the time
# zone stays, the hook is silent, and choosing by hand works again.
clear_log
is "turning off prints the new status" "$(datetime auto-timezone off | jq -c '[.autoTimezone, .autoTimezoneFailed, .timezone]')" '[false,false,"Europe/Lisbon"]'
[[ ! -e /etc/karchy/auto-timezone && ! -e /run/karchy/auto-timezone && ! -e /var/lib/karchy/auto-timezone-local ]] &&
  ok "the choice, the result and the kept place are gone" || bad "files left after off"
case "$(log)" in *iw*|*wifi-regdomain*) bad "off changed the Wi-Fi country: $(log)" ;; *) ok "off leaves the Wi-Fi country as it is" ;; esac
case "$(log)" in *"systemctl stop --no-block karchy-auto-timezone.service;"*) ok "a waiting lookup is called off" ;; *) bad "off: $(log)" ;; esac
is "hook: silent while off" "$(hook FULL wlan0 up)" ""
echo Asia/Tokyo >$t/answer
$helper update
is "a lookup while off changes nothing" "$(zone)" "Europe/Lisbon"
echo Europe/Berlin >/var/lib/karchy/auto-timezone-local
is "while off, the Wi-Fi country follows the time zone" "$(wifi)" "iw reg set PT;"
rm /var/lib/karchy/auto-timezone-local

# Turned on with a VPN connected: the time zone in force until then is the
# place the Wi-Fi country stays at.
printf 'wireguard\n' >$t/active
$helper on
is "on through a VPN: the server's time zone" "$(zone)" "Asia/Tokyo"
is "...the place before it is kept" "$(kept)" "Europe/Lisbon"
is "...and the Wi-Fi country stays" "$(wifi)" "iw reg set PT;"
$helper off
rm $t/active

# What the helper and the command turn away.
$helper 2>/dev/null; is "no verb" "$?" "64"
$helper on extra 2>/dev/null; is "two words" "$?" "64"
$helper sideways 2>/dev/null; is "an unknown verb" "$?" "64"
datetime auto-timezone maybe >/dev/null; is "auto-timezone takes on or off" "$?" "1"
exit $fails
CASES

unshare -rm bash -c "$inside" _ "$sandbox" "$root" bash "$sandbox/cases"
status=$?

# Outside the namespace this user isn't root: a change is refused.
"$root/system/datetime/auto-timezone" on 2>/dev/null
if [[ $? == 77 ]]; then echo "ok   on without root is refused"; else echo "FAIL on without root"; status=1; fi
"$root/system/datetime/auto-timezone" update 2>/dev/null
if [[ $? == 77 ]]; then echo "ok   update without root is refused"; else echo "FAIL update without root"; status=1; fi

((status == 0)) && echo "auto-timezone: all passed"
exit $status
