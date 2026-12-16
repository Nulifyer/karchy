#!/bin/bash
# karchy's DNS beside karchy's VPN (D-68, D-234): bin/karchy-network-dns and
# its dispatcher hook 95-karchy-dns. Usage: tests/network-dns-vpn.sh
#  - without the VPN: karchy's DNS on an untrusted network once it is online
#  - with the VPN needed on an untrusted network: the encrypted servers go on
#    the link at once (no connectivity wait, no probe), trust is the VPN's
#    answer for this connection and isn't asked again; until the VPN has
#    judged the connection the link is left alone
#  - a trusted network (On or Auto) keeps the network's DNS; unencrypted
#    settings leave the network's DNS under the VPN; Off, a stopped VPN, a
#    sign-in pause and a profile without DNS follow the rules without the VPN
#  - a second link the VPN doesn't use is judged on its own
#  - the hook acts on up, connectivity-change and down, not on DHCP changes
#
# Runs as an ordinary user and changes nothing on the machine: everything
# happens in a user namespace where this user plays root, with a made-up
# /etc, /run and /var/lib, and stand-ins over the programs that reach
# NetworkManager or the network:
#   nmcli        answers from /run/t (the active connections, each device's
#                connection path, DNS and connectivity, the VPN profile's
#                DNS); `device modify` is recorded and sets the device's DNS
#   ip           the default routes in /run/t/routes
#   karchy-trusted-networks  answers /run/t/trust.json, each call recorded
#   systemd-run, logger      recorded
#   busctl       the connectivity check is on
# shellcheck disable=SC2016 # the quoted scripts are for the inner shells
set -u
root=$(cd "$(dirname "$0")/.." && pwd)
for needed in jq unshare flock; do
  command -v "$needed" >/dev/null || { echo "network-dns-vpn: $needed is needed"; exit 2; }
done

sandbox=$(mktemp -d)
trap 'chmod -R u+rwx "$sandbox" 2>/dev/null; rm -rf "$sandbox"' EXIT
mkdir -p "$sandbox"/{etc.up,etc.work,bin.up,bin.work}
install -m755 "$root/bin/karchy-network-dns" "$sandbox/bin.up/karchy-network-dns"
install -m755 "$root/system/NetworkManager/dispatcher.d/95-karchy-dns" "$sandbox/hook"

stub() { cat >"$sandbox/bin.up/$1" && chmod 755 "$sandbox/bin.up/$1"; }
stub nmcli <<'STUB'
#!/bin/bash
t=/run/t
echo "nmcli $*" >>$t/nmcli
if [[ $1 == -g ]]; then
  field=$2 kind=$3 what=$5
  case "$kind $field" in
    "device GENERAL.CON-PATH") cat $t/dev/$what/path 2>/dev/null ;;
    "device IP4.DNS,IP6.DNS") cat $t/dev/$what/dns 2>/dev/null ;;
    "device GENERAL.IP4-CONNECTIVITY") cat $t/dev/$what/connectivity 2>/dev/null || echo "4 (full)" ;;
    "device GENERAL.IP6-CONNECTIVITY") echo "1 (none)" ;;
    "device GENERAL.CONNECTION") cat $t/dev/$what/uuid 2>/dev/null ;;
    "connection ipv4.dns")
      if [[ $what == vpn-profile ]]; then cat $t/vpn-dns 2>/dev/null; else cat $t/profile-dns 2>/dev/null; fi ;;
    "connection ipv4.method") echo auto ;;
    "connection ipv6.method") echo disabled ;;
    "connection ipv4.ignore-auto-dns") echo no ;;
    "connection connection.dns-over-tls") echo -1 ;;
    "connection connection.uuid") echo "$what" ;;
  esac
  exit 0
fi
if [[ "$1 $2 $3 $4 $5 $6 $7 $8" == "-t -e no -f UUID,TYPE,DEVICE,NAME connection show --active" ]]; then
  cat $t/active
  exit 0
fi
if [[ $1 == device && $2 == modify ]]; then
  device=$3
  shift 3
  echo "modify $device $*" >>$t/log
  while (($#)); do
    [[ $1 == ipv4.dns ]] && printf '%s\n' "${2//,/ | }" >$t/dev/$device/dns
    shift 2
  done
fi
exit 0
STUB
stub ip <<'STUB'
#!/bin/bash
[[ "$*" == "-4 route show default" ]] && cat /run/t/routes 2>/dev/null
exit 0
STUB
stub karchy-trusted-networks <<'STUB'
#!/bin/bash
echo "trusted-networks $*" >>/run/t/log
cat /run/t/trust.json
STUB
stub systemd-run <<'STUB'
#!/bin/bash
while (($#)); do
  [[ $1 == /usr/bin/karchy-network-dns ]] && { echo "background $2" >>/run/t/log; break; }
  shift
done
exit 0
STUB
stub logger <<'STUB'
#!/bin/bash
shift 3
echo "$*" >>/run/t/syslog
STUB
stub resolvectl <<'STUB'
#!/bin/bash
# `dns` lists the link's servers; `query` fails when /run/t/dot-blocked is there.
[[ $1 == dns ]] && { echo "Link 2 ($2): 9.9.9.9#dns.quad9.net"; exit 0; }
[[ ! -e /run/t/dot-blocked ]]
STUB
stub id <<'STUB'
#!/bin/bash
echo tester
STUB
stub runuser <<'STUB'
#!/bin/bash
while (($#)) && [[ $1 != -- ]]; do shift; done
shift
exec "$@"
STUB
stub karchy-i18n <<'STUB'
#!/bin/bash
echo "$*"
STUB
stub karchy-notification-send <<'STUB'
#!/bin/bash
echo "notify $*" >>/run/t/notified
STUB
stub busctl <<'STUB'
#!/bin/bash
echo "b true"
STUB

inside='
  sandbox=$1; shift
  mount -t overlay overlay -o "lowerdir=/etc,upperdir=$sandbox/etc.up,workdir=$sandbox/etc.work" /etc &&
    mount -t overlay overlay -o "lowerdir=/usr/bin,upperdir=$sandbox/bin.up,workdir=$sandbox/bin.work" /usr/bin &&
    mount -t tmpfs tmpfs /run && mount -t tmpfs tmpfs /var/lib || exit 90
  mkdir -p /run/t
  # A karchy computer has these, owned by the real root, not this one:
  # an empty folder over each, as a runner has none.
  for d in /etc/karchy /etc/karchy-vpn; do if [[ -d $d ]]; then mount -t tmpfs tmpfs "$d" || exit 90; fi; done
  export HOOK=$sandbox/hook PATH=/usr/bin
  exec "$@"'
if ! unshare -rm bash -c "$inside" _ "$sandbox" true 2>/dev/null; then
  echo "skip network-dns-vpn (no user namespace with an overlay here)"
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
is() { if [[ $2 == "$3" ]]; then ok "$1"; else bad "$1: got [$2], want [$3]"; fi; }
dns=/usr/bin/karchy-network-dns
state() { sed -n 's/^state=//p' /run/karchy/dns/$1; }
log() { [[ -e $t/log ]] && tr '\n' ';' <$t/log; }
clear_log() { rm -f $t/log; }
asked() { grep -c '^trusted-networks' $t/log 2>/dev/null; }
# link <device> <path> <connectivity>: a connected Wi-Fi or Ethernet device
link() {
  mkdir -p $t/dev/$1
  echo "$2" >$t/dev/$1/path
  echo "$3" >$t/dev/$1/connectivity
  echo "192.168.1.1" >$t/dev/$1/dns
}
# trust <device> <true|false>...: what karchy-trusted-networks answers
trust() {
  local out=""
  while (($#)); do out+=$(jq -cn --arg d "$1" --argjson t "$2" '{device: $d, trusted: $t}'); shift 2; done
  jq -s '{active: .}' <<<"$out" >$t/trust.json
}
vpn() { # vpn <mode>: karchy's VPN set up, in that mode
  mkdir -p /etc/karchy-vpn /var/lib/karchy-vpn /run/karchy-vpn
  printf '%s\n' VPN_CONNECTION=vpn-profile VPN_INTERFACE=wg0 VPN_DNS=10.66.0.1 >/etc/karchy-vpn/config
  echo "$1" >/var/lib/karchy-vpn/mode
  echo 10.66.0.1 >$t/vpn-dns
}
judged() { printf '%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "x" >/run/karchy-vpn/trust; }
quad9='modify wlan0 ipv4.ignore-auto-dns yes ipv4.dns dns+tls://9.9.9.9#dns.quad9.net,dns+tls://149.112.112.112#dns.quad9.net connection.dns-over-tls yes'

echo "aaaaaaaa-0000-0000-0000-000000000001:802-11-wireless:wlan0:Cafe" >$t/active
echo "default via 192.168.1.1 dev wlan0 proto dhcp metric 600" >$t/routes
link wlan0 /c/1 "4 (full)"
trust wlan0 false

# Without the VPN: karchy's own rules.
$dns apply
is "no VPN: trust asked" "$(asked)" "1"
is "no VPN: Quad9 over TLS once online, then the probe" "$(log)" "trusted-networks status --json;$quad9;background probe;"
is "no VPN: applied" "$(state wlan0)" "applied"

# The VPN in Auto on the same untrusted network, a new connection. The
# policy hasn't judged it yet: the link is left alone, nobody is pinged.
vpn auto
link wlan0 /c/2 "3 (limited)"
clear_log
$dns apply
is "VPN deciding: nothing asked or changed" "$(log)" ""
is "VPN deciding: waiting" "$(state wlan0)" "waiting"

# The policy's answer: untrusted. Encrypted DNS at once, though the
# connectivity check is limited (the kill switch), and no probe.
judged wlan0 /c/2 false
$dns apply wlan0
is "VPN untrusted: trust not asked again; Quad9 over TLS at once, no probe" "$(log)" "$quad9;"
is "VPN untrusted: vpn" "$(state wlan0)" "vpn"
grep -q "the VPN's DNS answers every name here" $t/syslog && ok "the log says the VPN's DNS answers" || bad "the log line"
clear_log
$dns apply
is "VPN untrusted, again: nothing changes" "$(log)" ""
is "VPN untrusted, again: vpn" "$(state wlan0)" "vpn"

# On mode on a trusted network: the router keeps its own names.
vpn on
judged wlan0 /c/2 true
$dns apply
case "$(log)" in "modify wlan0 ipv4.dns  ipv4.ignore-auto-dns no"*) ok "On, trusted: the network's DNS back" ;; *) bad "On, trusted: $(log)" ;; esac
is "On, trusted: trust not asked" "$(asked)" "0"
is "On, trusted: network" "$(state wlan0)" "network"

# Untrusted in On mode, then Auto on a trusted network.
judged wlan0 /c/2 false
clear_log
$dns apply
is "On, untrusted: Quad9 over TLS" "$(log)" "$quad9;"
is "On, untrusted: vpn" "$(state wlan0)" "vpn"
vpn auto
judged wlan0 /c/2 true
clear_log
$dns apply
case "$(log)" in "modify wlan0 ipv4.dns  "*) ok "Auto, trusted: the network's DNS back" ;; *) bad "Auto, trusted: $(log)" ;; esac
is "Auto, trusted: network" "$(state wlan0)" "network"

# Unencrypted settings: nothing the kill switch lets out, so the network's
# DNS stays under the VPN.
mkdir -p /etc/karchy
echo encrypted=no >/etc/karchy/dns
judged wlan0 /c/2 false
clear_log
$dns apply
is "unencrypted, VPN untrusted: the link is left as it is" "$(log)" ""
is "unencrypted, VPN untrusted: vpn" "$(state wlan0)" "vpn"
rm /etc/karchy/dns
$dns apply
clear_log

# The VPN turned off on that network: what it left counts as karchy's DNS,
# checked with the probe; trust is asked again.
echo off >/var/lib/karchy-vpn/mode
$dns apply
is "Off after the VPN: trust asked, the probe checks the servers" "$(log)" "trusted-networks status --json;background probe;"
is "Off after the VPN: applied" "$(state wlan0)" "applied"

# A stopped VPN (its package going), a sign-in pause and a profile without
# DNS: the rules without the VPN, trust asked.
link wlan0 /c/3 "4 (full)"
for case in stopped pause no-dns; do
  vpn auto
  judged wlan0 /c/3 false
  rm -f /run/karchy-vpn/stopped /run/karchy-vpn/pause
  case $case in
    stopped) : >/run/karchy-vpn/stopped ;;
    pause) echo "$(( $(date +%s) + 300 )) wlan0" >/run/karchy-vpn/pause ;;
    no-dns) : >$t/vpn-dns ;;
  esac
  rm -f /run/karchy/dns/wlan0
  clear_log
  $dns apply
  is "$case: trust asked, karchy's own rules" "$(log)" "trusted-networks status --json;$quad9;background probe;"
done
rm -f /run/karchy-vpn/stopped /run/karchy-vpn/pause
echo 10.66.0.1 >$t/vpn-dns

# A second link the VPN doesn't use is judged on its own.
echo "aaaaaaaa-0000-0000-0000-000000000002:802-3-ethernet:eth0:Desk" >>$t/active
link eth0 /c/9 "4 (full)"
trust wlan0 false eth0 true
link wlan0 /c/4 "3 (limited)"
judged wlan0 /c/4 false
clear_log
$dns apply
is "two links: trust asked once, for the one the VPN doesn't use" "$(asked)" "1"
is "two links: the VPN's link" "$(state wlan0)" "vpn"
is "two links: the other one, trusted" "$(state eth0)" "network"

# Encrypted DNS that the network blocks: the link falls back to the
# network's DNS, the person is told once, and it shows in the status until
# the link reconnects.
rm -rf /etc/karchy-vpn /var/lib/karchy-vpn /run/karchy-vpn /etc/karchy/dns /run/karchy/dns
mkdir -p /run/user/1000
python3 -c "import socket; socket.socket(socket.AF_UNIX).bind('/run/user/1000/bus')"
echo "Cafe" >$t/dev/wlan0/uuid
link wlan0 /c/10 "4 (full)"
trust wlan0 false
rm -f $t/notified
$dns apply
touch $t/dot-blocked
$dns probe wlan0
is "fallback: state" "$(state wlan0)" "fallback"
is "fallback: one notification, with the network's name" "$(cat $t/notified)" "notify -u normal -t 10000 --app-name karchy-network-dns dns.fallbackNamed Cafe dns.fallbackBody"
$dns probe wlan0
$dns apply wlan0
is "fallback: a second probe and apply post nothing more" "$(grep -c '^notify' $t/notified)" "1"
is "status: the network's DNS, encrypted DNS unreachable" "$($dns status | jq -c '.links[] | select(.device == "wlan0") | [.state, .dns, .reason]')" '["fallback","network","encrypted-dns-unreachable"]'
link wlan0 /c/11 "4 (full)"
rm -f $t/dot-blocked
$dns apply
is "reconnect: encrypted DNS applied again" "$(state wlan0)" "applied"
is "reconnect: the reason is gone" "$($dns status | jq -r '.links[] | select(.device == "wlan0") | has("reason")')" "false"
is "reconnect: no second notification" "$(grep -c '^notify' $t/notified)" "1"

# The dispatcher's hook.
hook() { clear_log; rm -f $t/nmcli; sh "$HOOK" "$@"; }
hook wlan0 dhcp4-change
is "hook: a DHCP change runs nothing" "$(cat $t/nmcli 2>/dev/null)" ""
hook wlan0 dhcp6-change
is "hook: nor does a DHCPv6 change" "$(cat $t/nmcli 2>/dev/null)" ""
hook wlan0 up
[[ -s $t/nmcli ]] && ok "hook: up applies" || bad "hook: up ran nothing"
hook "" connectivity-change
[[ -s $t/nmcli ]] && ok "hook: connectivity-change applies" || bad "hook: connectivity-change ran nothing"
hook wlan0 down
[[ ! -e /run/karchy/dns/wlan0 ]] && ok "hook: down forgets the link" || bad "hook: down kept the link's state"

exit $fails
CASES

unshare -rm bash -c "$inside" _ "$sandbox" bash "$sandbox/cases"
