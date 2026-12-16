#!/bin/bash
# karchy-network-status --verbose against stand-in ip, nmcli and ping: the
# link that waits at a sign-in page is named (portal_iface) when it is the
# Wi-Fi or Ethernet link carrying the default route, for that route's address
# family. NetworkManager's overall verdict can't say it: it ranks "limited"
# above "portal", so a second connection without internet hides the page.
#   tests/network-status.sh [path to karchy-network-status]
set -u
P=$(realpath "${1:-$(dirname "$0")/../bin/karchy-network-status}")
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
fails=0
t() { local name=$1; shift; if "$@"; then echo "ok   $name"; else echo "FAIL $name"; fails=1; fi; }

mkdir "$T/bin"
# ROUTE4 and ROUTE6: the default routes of the main table, as `ip -j` prints
# them. LINKS: every link, for the tunnel list.
cat >"$T/bin/ip" <<'S'
#!/bin/bash
case " $* " in
  *" link show "*) echo "${LINKS:-[]}" ;;
  *" -4 route show default "*) echo "${ROUTE4:-[]}" ;;
  *" -6 route show default "*) echo "${ROUTE6:-[]}" ;;
  *" route get "*) exit 2 ;;
  *) echo '[]' ;;
esac
S
# DEVICES: nmcli's device list. It is only given to the call the command
# makes, in the C locale, so a call that reads translated words gets nothing.
cat >"$T/bin/nmcli" <<'S'
#!/bin/bash
if [[ $* == "-t -f DEVICE,TYPE,STATE,IP4-CONNECTIVITY,IP6-CONNECTIVITY device status" ]]; then
  [[ ${LC_ALL:-} == "C" ]] && printf '%s\n' "${DEVICES:-}"
fi
exit 0
S
printf '#!/bin/bash\nexit 1\n' >"$T/bin/ping"
chmod +x "$T/bin/"*
bindir=$(dirname "$P")
export PATH=$T/bin:$bindir:$PATH

portal() { "$P" --verbose | sed -n 's/^portal_iface\t//p'; }
eth0='[{"dst":"default","gateway":"10.0.0.1","dev":"eth0","metric":100}]'
wlan0='[{"dst":"default","gateway":"192.168.77.1","dev":"wlan0","metric":600}]'
wlan0v6='[{"dst":"default","gateway":"fe80::1","dev":"wlan0","metric":600}]'

export ROUTE4=$wlan0 DEVICES=$'eth0:ethernet:connected:limited:none\nwlan0:wifi:connected:portal:none'
t "the Wi-Fi in use waits at a sign-in page beside a cable without internet" test "$(portal)" = "wlan0"
t "the link's own details still follow" grep -qx $'iface\twlan0' <("$P" --verbose)

export ROUTE4=$eth0
t "a sign-in page on a link that doesn't carry the default route is not named" test -z "$(portal)"

export ROUTE4='[]' ROUTE6=$wlan0v6 DEVICES='wlan0:wifi:connected:none:portal'
t "an IPv6-only link at a sign-in page is named" test "$(portal)" = "wlan0"

export ROUTE4=$eth0 DEVICES=$'eth0:ethernet:connected:limited:none\nwlan0:wifi:connected:none:portal'
t "the IPv6 route's link is named beside an IPv4 route without internet" test "$(portal)" = "wlan0"

export DEVICES=$'eth0:ethernet:connected:limited:portal\nwlan0:wifi:connected:portal:limited'
t "the verdict has to be the route's own address family" test -z "$(portal)"

export ROUTE4=$wlan0 ROUTE6='[{"dst":"default","gateway":"fe80::1","dev":"eth0","metric":100}]'
export DEVICES=$'eth0:ethernet:connected:none:portal\nwlan0:wifi:connected:portal:none'
t "IPv4 comes first when both routes wait at a sign-in page" test "$(portal)" = "wlan0"

export ROUTE4='[{"dst":"default","gateway":"10.9.0.1","dev":"wg0","metric":50}]' ROUTE6='[]'
export LINKS='[{"ifname":"wg0","linkinfo":{"info_kind":"wireguard"}}]'
export DEVICES=$'eth0:ethernet:connected:limited:none\nwg0:wireguard:connected:portal:none'
t "a tunnel is never the link at a sign-in page" test -z "$(portal)"

export ROUTE4=$wlan0 LINKS='[]' DEVICES=$'eth0:ethernet:connected:limited:none\nwlan0:wifi:connecting (getting IP configuration):portal:none'
t "a link that is still connecting is not named" test -z "$(portal)"

export ROUTE4='[]' DEVICES='wlan0:wifi:connected:portal:none'
t "no default route: nothing is named and the command exits 0" test "$("$P" --verbose; echo "rc=$?")" = "rc=0"
exit "$fails"
