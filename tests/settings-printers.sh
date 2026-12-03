#!/bin/bash
# karchy-settings-printers against stand-in CUPS commands: the status it
# reads from lpstat and lpoptions, what discover leaves out (a printer
# cups-browsed already added), add by address, an address already added,
# lpadmin through pkexec when CUPS wants an administrator (cancelled: 130),
# and no CUPS at all.
#   tests/settings-printers.sh [path to karchy-settings-printers]
set -u
P=$(realpath "${1:-$(dirname "$0")/../bin/karchy-settings-printers}")
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
fails=0
t() { local name=$1; shift; if "$@"; then echo "ok   $name"; else echo "FAIL $name"; fails=1; fi; }

mkdir -p "$T/bin" "$T/q"
export LOG=$T/log Q=$T/q PATH=$T/bin:/usr/bin
# A queue is a file $Q/<name> holding its lpoptions line; $Q/.default names the default.
cat >"$T/bin/lpstat" <<'S'
#!/bin/bash
case $1 in
  -p) for f in "$Q"/*; do [[ -e $f ]] && echo "printer ${f##*/} is idle.  enabled since Wed"; done ;;
  -d) if [[ -s $Q/.default ]]; then echo "system default destination: $(cat "$Q/.default")"; else echo "no system default destination"; fi ;;
  -o) [[ -e $Q/Office ]] && printf 'Office-3 tester 1024 Wed\nOffice-4 tester 1024 Wed\n' ;;
esac
S
cat >"$T/bin/lpoptions" <<'S'
#!/bin/bash
case $1 in
  -p) cat "$Q/$2" 2>/dev/null ;;
  -d) echo "$2" >"$Q/.default" ;;
esac
S
cat >"$T/bin/lpadmin" <<'S'
#!/bin/bash
echo "lpadmin $*" >>"$LOG"
if [[ -n ${FAKE_ADMIN_DENIED:-} ]]; then echo "lpadmin: Forbidden" >&2; exit 1; fi
case $1 in
  -x) rm -f "$Q/$2" ;;
  -p)
    name=$2; shift 2; uri="" desc=""
    while (($#)); do case $1 in -v) uri=$2; shift ;; -D) desc=$2; shift ;; esac; shift; done
    if [[ $uri == *unreachable* ]]; then echo "lpadmin: Unable to connect to unreachable:631: Host is down" >&2; exit 1; fi
    if [[ -e $Q/$name ]]; then
      [[ -n $desc ]] && sed -i "s|printer-info='[^']*'|printer-info='$desc'|" "$Q/$name"
    else
      echo "device-uri=$uri printer-info='$desc' printer-make-and-model='Laser 5 - IPP Everywhere' printer-state=3 printer-state-reasons=none" >"$Q/$name"
    fi ;;
esac
S
cat >"$T/bin/pkexec" <<'S'
#!/bin/bash
echo "pkexec $*" >>"$LOG"
exit "${FAKE_PKEXEC_RC:-126}"
S
cat >"$T/bin/lpinfo" <<'S'
#!/bin/bash
cat <<'L'
Device: uri = ipp
        class = network
        info = Internet Printing Protocol (ipp)
        make-and-model = Unknown
Device: uri = dnssd://Hall%20Printer._ipps._tcp.local/
        class = network
        info = Canon PIXMA G620 (driverless)
        make-and-model = Canon PIXMA G620
Device: uri = ipps://EPSON%20ET-2850._ipps._tcp.local/
        class = network
        info = EPSON ET-2850 Series
        make-and-model = EPSON ET-2850
L
S
printf '#!/bin/bash\nexit 1\n' >"$T/bin/systemctl"
chmod +x "$T/bin/"*

echo "device-uri=ipp://10.0.0.5/ipp/print printer-info='Brother HL-L2350DW' printer-make-and-model='Brother HL-L2350DW' printer-state=3 printer-state-reasons=toner-low-warning,paused" >"$Q/Office"
echo "device-uri=dnssd://Hall%20Printer._ipps._tcp.local/?uuid=1 printer-info='Hall Printer' printer-state=5 printer-state-reasons=offline-report" >"$Q/Hall_Printer"
echo Office >"$Q/.default"

s=$("$P" status)
t "status: both printers, by description" test "$(jq -r '[.printers[].name] | join(" ")' <<<"$s")" = "Office Hall_Printer"
t "status: the default, its jobs, a reason without its ending" \
  test "$(jq -c '.printers[0] | [.default, .jobs, .state, .reasons]' <<<"$s")" = '[true,2,"idle",["toner-low"]]'
t "status: a stopped printer and why" test "$(jq -c '.printers[1] | [.state, .reasons]' <<<"$s")" = '["stopped",["offline"]]'
t "status: not announcing (avahi off)" test "$(jq -r .announcing <<<"$s")" = false

t "discover: leaves out what cups-browsed added, keeps the rest" \
  test "$("$P" discover | jq -r '[.found[].description] | join(",")')" = "EPSON ET-2850 Series"

: >"$LOG"
"$P" add-address 10.0.0.9 >/dev/null
t "add-address: an IPP Everywhere queue at /ipp/print" grep -q -- '-p 10.0.0.9 -E -v ipp://10.0.0.9/ipp/print -m everywhere' "$LOG"
t "add-address: described by its model, without '- IPP Everywhere'" grep -q "printer-info='Laser 5'" "$Q/10.0.0.9"
err=$("$P" add-address 10.0.0.9 2>&1); rc=$?
t "add-address again: refused, naming it" test "$rc:$err" = "2:That printer is already added as Laser 5."
err=$("$P" add-address unreachable 2>&1); rc=$?
t "an address nothing answers at: one sentence" test "$rc:$err" = "2:No printer answered at unreachable. Check the address, and that the printer is on."
err=$("$P" add "usb://Brother/HL" 2>&1); rc=$?
t "a printer that needs a driver: sent to Print Settings" test "$rc" = 2

rm -f "$Q/.default"
"$P" add "ipps://EPSON%20ET-2850._ipps._tcp.local/" "EPSON ET-2850 Series" >/dev/null
t "the first default: the printer just added" test "$(cat "$Q/.default")" = "EPSON-ET-2850-Series"

"$P" default Office >/dev/null
t "default: lpoptions -d" test "$(cat "$Q/.default")" = Office

: >"$LOG"
FAKE_ADMIN_DENIED=1 "$P" remove Office >/dev/null 2>&1; rc=$?
t "remove as a standard user: pkexec, and a cancelled prompt exits 130" test "$rc" = 130
t "remove: pkexec runs /usr/bin/lpadmin" grep -q 'pkexec /usr/bin/lpadmin -x Office' "$LOG"
"$P" remove Office >/dev/null
t "remove: the queue is gone" test ! -e "$Q/Office"

rm "$T/bin/lpadmin"
"$P" available; rc=$?
t "no CUPS: available exits 1" test "$rc" = 1
err=$("$P" status 2>&1); rc=$?
t "no CUPS: status says so" test "$rc:$err" = "2:Printing isn't installed. Add Printers & scanners in Quick install."

exit "$fails"
