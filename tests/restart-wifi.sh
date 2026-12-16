#!/bin/bash
# karchy-restart-wifi against stand-in systemctl, rfkill and nmcli: it ends
# with exit 0 when the radios are unblocked, and with exit 1 and one sentence
# when a radio is still blocked by a hardware switch, which `rfkill list`
# alone reports as success.
#   tests/restart-wifi.sh [path to karchy-restart-wifi]
set -u
P=$(realpath "${1:-$(dirname "$0")/../bin/karchy-restart-wifi}")
root=$(cd "$(dirname "$0")/.." && pwd)
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
fails=0
t() { local name=$1; shift; if "$@"; then echo "ok   $name"; else echo "FAIL $name"; fails=1; fi; }

mkdir "$T/bin"
printf '#!/bin/bash\nexit 0\n' >"$T/bin/systemctl"
printf '#!/bin/bash\nexit 0\n' >"$T/bin/nmcli"
# HARD: each Wi-Fi radio's hardware block, one per line. The column is only
# given in the C locale, as the command has to read it.
cat >"$T/bin/rfkill" <<'S'
#!/bin/bash
case "$*" in
  "unblock wifi") ;;
  "list wifi") echo "0: phy0: Wireless LAN" ;;
  "--raw --noheadings --output HARD list wifi") [[ ${LC_ALL:-} == "C" ]] && printf '%s\n' "$HARD" ;;
  *) exit 2 ;;
esac
S
chmod +x "$T/bin/"*
export PATH=$T/bin:$root/bin:$PATH KARCHY_PATH=$root LANG=C.UTF-8

HARD=unblocked "$P" >/dev/null 2>"$T/err"; rc=$?
t "unblocked radios: exit 0" test "$rc" = 0
t "and nothing on stderr" test ! -s "$T/err"

HARD=$'unblocked\nblocked' "$P" >/dev/null 2>"$T/err"; rc=$?
t "one radio still blocked by its switch: exit 1" test "$rc" = 1
t "and it says where to turn Wi-Fi on" grep -q "wireless switch or key" "$T/err"
exit "$fails"
