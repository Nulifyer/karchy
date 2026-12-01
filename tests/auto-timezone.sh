#!/bin/bash
# "Set time zone automatically" (D-219): the root helper
# system/datetime/auto-timezone, karchy-settings-datetime's side of it, and
# the NetworkManager dispatcher hook. Usage: tests/auto-timezone.sh
#
# Runs as an ordinary user and changes nothing on the machine: everything
# happens in a user namespace where this user plays root, with a made-up
# /etc/karchy and /run, the checkout's helper in /usr/lib/karchy, and made-up
# programs over the ones that reach the network or the system:
#   tzupdate     prints what /run/t/answer holds (nothing: no answer) and
#                records how it was run
#   setpriv      runs the command as it is (this user is root here)
#   timedatectl  the time zone is the file /run/t/zone; `set-timezone` writes it
#   systemctl, karchy-shell, karchy-bar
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
install -m755 "$root/system/NetworkManager/dispatcher.d/92-karchy-auto-timezone" "$sandbox/hook"

stub() { cat >"$sandbox/bin.up/$1" && chmod 755 "$sandbox/bin.up/$1"; }
stub nmcli <<'STUB'
#!/bin/bash
[[ "$*" == "-t -f CONNECTIVITY general" ]] && cat /run/t/connectivity 2>/dev/null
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
    mount -t tmpfs tmpfs /run || exit 90
  mkdir -p /run/t
  rm -rf /etc/karchy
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
[[ ! -e /etc/karchy/auto-timezone && ! -e /run/karchy/auto-timezone ]] && ok "the choice and the result are gone" || bad "files left after off"
case "$(log)" in *"systemctl stop --no-block karchy-auto-timezone.service;"*) ok "a waiting lookup is called off" ;; *) bad "off: $(log)" ;; esac
is "hook: silent while off" "$(hook FULL wlan0 up)" ""
echo Asia/Tokyo >$t/answer
$helper update
is "a lookup while off changes nothing" "$(zone)" "Europe/Lisbon"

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
