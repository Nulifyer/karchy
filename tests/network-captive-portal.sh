#!/bin/bash
# karchy-network-captive-portal against stand-in karchy-launch-webapp, nmcli,
# hyprctl and karchy-vpn: the sign-in page opens in a browser profile of its
# own (a data folder in the runtime folder, with the flags that keep the
# person's extensions, proxy and HTTPS upgrades out), its windows are closed
# once NetworkManager says the internet is reachable, and the profile is
# deleted when the sign-in ends: after a sign-in, after the person closed the
# window, after a browser that didn't start. A second click opens in the same
# browser and never in a profile that is being deleted. The person's answer to
# Brave Origin's question of a new profile is carried into it.
# The stand-in browser is a script that stays for as long as its window would,
# found by pgrep as a real one is, by the data folder on its command line.
#   tests/network-captive-portal.sh [path to karchy-network-captive-portal]
set -u
P=$(realpath "${1:-$(dirname "$0")/../bin/karchy-network-captive-portal}")
T=$(mktemp -d)
trap 'pkill -f -- "--user-data-dir=$T/run/" 2>/dev/null; rm -rf "$T"' EXIT
fails=0
t() { local name=$1; shift; if "$@"; then echo "ok   $name"; else echo "FAIL $name"; fails=1; fi; }

mkdir "$T/bin" "$T/run"
chmod 700 "$T/run"
# The browser: it notes how it was started, then stays until its window is
# closed (CLOSED, which the stand-in hyprctl makes) or its own HOLD file goes.
cat >"$T/bin/karchy-launch-webapp" <<'S'
#!/bin/bash
printf '%s\n' "$*" >>"$LOG/webapp"
echo $$ >>"$LOG/browser-pids"
for arg in "$@"; do
  [[ $arg == --user-data-dir=* && -e ${arg#--user-data-dir=}/left-behind ]] && echo stale >>"$LOG/webapp"
  [[ $arg == --user-data-dir=* && -e "${arg#--user-data-dir=}/Local State" ]] && cp "${arg#--user-data-dir=}/Local State" "$LOG/local-state"
done
[[ -n ${BROWSER_STATUS:-} ]] && exit "$BROWSER_STATUS"
if [[ -n ${BROWSER_HOLD:-} ]]; then
  : >"$BROWSER_HOLD.ready"
  while [[ -e $BROWSER_HOLD ]]; do /usr/bin/sleep 0.02; done
  exit 0
fi
while [[ ! -e $LOG/closed ]]; do /usr/bin/sleep 0.02; done
S
# NetworkManager: "portal" for PORTAL_CHECKS checks, then "full", and only in
# the C locale, as the command has to read it.
cat >"$T/bin/nmcli" <<'S'
#!/bin/bash
count=$(( $(cat "$LOG/checks" 2>/dev/null || echo 0) + 1 ))
echo "$count" >"$LOG/checks"
if [[ ${LC_ALL:-} != "C" ]]; then echo vollständig
elif (( count > ${PORTAL_CHECKS:-2} )); then echo full
else echo portal; fi
S
# Hyprland: the sign-in page's window, a window the portal opened in the same
# browser, and somebody else's; a close is noted and ends the browsers.
cat >"$T/bin/hyprctl" <<'S'
#!/bin/bash
if [[ $1 == "clients" ]]; then
  if [[ -e $LOG/closed ]]; then echo "[]"; exit 0; fi
  pid=$(head -n 1 "$LOG/browser-pids" 2>/dev/null || echo 0)
  printf '[{"address":"0xa1","class":"chromium-neverssl.com__-Default","pid":%s},{"address":"0xa2","class":"chromium","pid":%s},{"address":"0xa3","class":"firefox","pid":1}]\n' "$pid" "$pid"
else
  printf '%s\n' "$*" >>"$LOG/hyprctl"
  [[ $* == *0xa2* ]] && : >"$LOG/closed"
fi
exit 0
S
printf '#!/bin/bash\nexit 0\n' >"$T/bin/karchy-vpn"
# The waits, short: the command's own pauses are not what is tested.
printf '#!/bin/bash\nexec /usr/bin/sleep 0.02\n' >"$T/bin/sleep"
chmod +x "$T/bin/"*
bindir=$(dirname "$P")
profile=$T/run/karchy-captive-portal

# portal [VAR=value...]: one click on "Sign in", with a fresh log.
portal() {
  env "$@" LOG="$T/log" XDG_RUNTIME_DIR="$T/run" XDG_CONFIG_HOME="$T/config" LC_ALL=C.UTF-8 PATH="$T/bin:$bindir:$PATH" \
    timeout 30 "$P" http://neverssl.com
}
fresh() { rm -rf "$T/log"; mkdir "$T/log"; }
checks() { cat "$T/log/checks" 2>/dev/null || echo 0; }
wait_for() { for (( n = 0; n < 500; n++ )); do [[ -e $1 ]] && return 0; /usr/bin/sleep 0.02; done; return 1; }

fresh
portal
t "a sign-in ends well" test $? -eq 0
started=$(head -n 1 "$T/log/webapp")
t "the page opens in a profile of its own, in the runtime folder" \
  grep -q "^http://neverssl.com --user-data-dir=$profile " <<<"$started"
t "without the person's proxy, extensions, keyring or first-run pages" \
  grep -q -- "--no-proxy-server --disable-extensions --no-first-run --no-default-browser-check --password-store=basic" <<<"$started"
t "HTTPS upgrades are off, so the portal can intercept the page" grep -q -- "--disable-features=HttpsUpgrades," <<<"$started"
t "not in a private window, which upgrades to HTTPS by itself" test "$(grep -c -- --incognito <<<"$started")" = 0
t "the wait ends when NetworkManager says the internet is reachable" test "$(checks)" = 3
t "the sign-in page's window is closed" grep -q 'window = "address:0xa1"' "$T/log/hyprctl"
t "a window the portal opened in the sign-in browser is closed too" grep -q 'window = "address:0xa2"' "$T/log/hyprctl"
t "nobody else's window is closed" test "$(grep -c 0xa3 "$T/log/hyprctl")" = 0
t "the profile is deleted when the sign-in ends" test ! -e "$profile"
t "a profile that starts empty where the person never answered Brave Origin's question" test ! -e "$T/log/local-state"

# Brave Origin's question of a new profile (buy it, or use it for free): the
# person's own answer goes with the sign-in profile, and only a yes.
origin=$T/config/BraveSoftware/Brave-Origin
mkdir -p "$origin"
fresh
printf '%s\n' '{"brave":{"origin":{"free_tier_accepted":true},"referral":{"promo_code":"BRV001"}}}' >"$origin/Local State"
portal
t "the person's answer to Brave Origin's question starts the sign-in profile" \
  test "$(jq -c . "$T/log/local-state" 2>/dev/null)" = '{"brave":{"origin":{"free_tier_accepted":true}}}'
fresh
printf '%s\n' '{"brave":{"origin":{"free_tier_accepted":false}}}' >"$origin/Local State"
portal
t "an answer that isn't a yes is not carried" test ! -e "$T/log/local-state"
fresh
printf '%s\n' 'not json' >"$origin/Local State"
portal
t "a file that can't be read still opens the page" grep -q "^http://neverssl.com " "$T/log/webapp"
rm -rf "$T/config"

# The person closes the window: the wait ends there, nothing is closed.
fresh
: >"$T/hold1"
portal BROWSER_HOLD="$T/hold1" PORTAL_CHECKS=100000 &
watcher=$!
wait_for "$T/hold1.ready"
t "the profile is there while the page is open" test -d "$profile"
rm -f "$T/hold1"
wait "$watcher"
t "closing the sign-in window ends the wait" test $? -eq 0
t "nothing was closed for the person" test ! -e "$T/log/hyprctl"
t "the profile is deleted after the window was closed" test ! -e "$profile"
rm -f "$T/hold1.ready"

# A browser that doesn't start: no window to sign in with.
fresh
portal BROWSER_STATUS=1 PORTAL_CHECKS=100000
t "a browser that didn't start ends the wait with a failure" test $? -eq 1
t "and leaves no profile" test ! -e "$profile"

# What an earlier sign-in left: the next one starts clean.
fresh
mkdir -p "$profile"
: >"$profile/left-behind"
portal
t "a profile left behind is not the one a new sign-in opens" test "$(grep -c stale "$T/log/webapp")" = 0

# A second click while the first still waits: the same browser, and the wait
# goes on for as long as either window is open.
fresh
: >"$T/hold1"
: >"$T/hold2"
portal BROWSER_HOLD="$T/hold1" PORTAL_CHECKS=100000 &
watcher=$!
wait_for "$T/hold1.ready"
portal BROWSER_HOLD="$T/hold2" PORTAL_CHECKS=100000
t "a second click returns at once" test $? -eq 0
wait_for "$T/hold2.ready"
t "it opens in the profile of the sign-in in progress" \
  test "$(grep -c "^http://neverssl.com --user-data-dir=$profile " "$T/log/webapp")" = 2
rm -f "$T/hold1"
before=$(checks)
for (( n = 0; n < 500 && $(checks) < before + 5; n++ )); do /usr/bin/sleep 0.02; done
t "the wait goes on while the second window is open" kill -0 "$watcher"
t "and its profile stays" test -d "$profile"
rm -f "$T/hold2"
wait "$watcher"
t "the wait ends when the last window is closed" test $? -eq 0
t "and the profile goes with it" test ! -e "$profile"

exit "$fails"
