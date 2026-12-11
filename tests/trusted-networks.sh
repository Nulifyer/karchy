#!/bin/bash
# karchy-trusted-networks as a user, against stand-in nmcli, ip and ping: a
# connected network whose router doesn't answer is listed with no router
# address, and the command goes on (under set -e an empty router lookup used to end it with
# code 1, which Settings showed as "The command stopped with code 1").
#   tests/trusted-networks.sh [path to karchy-trusted-networks]
set -u
P=$(realpath "${1:-$(dirname "$0")/../bin/karchy-trusted-networks}")
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
fails=0
t() { local name=$1; shift; if "$@"; then echo "ok   $name"; else echo "FAIL $name"; fails=1; fi; }

mkdir "$T/bin"
cat >"$T/bin/nmcli" <<'S'
#!/bin/bash
case " $* " in
  *" connection show --active "*) echo "11111111-2222-3333-4444-555555555555:802-3-ethernet:eth0:Wired connection 1" ;;
  *" -f UUID,TYPE,NAME connection show "*) echo "11111111-2222-3333-4444-555555555555:802-3-ethernet:Wired connection 1" ;;
  *" IP4.GATEWAY "*) echo "192.168.1.1" ;;
esac
exit 0
S
# The router answers when $FAKE_ROUTER is set.
cat >"$T/bin/ip" <<'S'
#!/bin/bash
if [[ -n ${FAKE_ROUTER:-} ]]; then
  echo '[{"dst":"192.168.1.1","lladdr":"aa:bb:cc:dd:ee:ff","state":["REACHABLE"]}]'
else
  echo '[]'
fi
S
printf '#!/bin/bash\nexit 1\n' >"$T/bin/ping"
chmod +x "$T/bin/"*
export PATH=$T/bin:$PATH

out=$("$P" status --json 2>"$T/err"); rc=$?
t "no answer from the router: status still exits 0" test "$rc" = 0
t "no answer from the router: the network is listed, with no router address" \
  test "$(jq -r '.active[0] | "\(.uuid) \(.router_mac)"' <<<"$out" 2>/dev/null)" = "11111111-2222-3333-4444-555555555555 null"

out=$(FAKE_ROUTER=1 "$P" status --json 2>"$T/err"); rc=$?
t "the router answers: its address is read" \
  test "$rc:$(jq -r '.active[0].router_mac' <<<"$out" 2>/dev/null)" = "0:aa:bb:cc:dd:ee:ff"

# Settings runs `set` through pkexec, and the VPN's control refuses all but its
# mode commands to a pkexec caller (exit 2), so the refresh after a trust
# change must go without pkexec's mark, or the VPN keeps acting on the old
# trust until the next network change.
t "a trust change reaches the VPN without pkexec's mark" \
  grep -q '^ *\[\[ ! -x /usr/lib/karchy-vpn/control \]\] || env -u PKEXEC_UID /usr/lib/karchy-vpn/control refresh || true$' "$P"
exit "$fails"
