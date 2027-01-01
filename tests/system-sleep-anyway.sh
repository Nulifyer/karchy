#!/bin/bash
# Sleep while an app keeps the computer awake (D-388): karchy-system names the
# app and asks, and root's helper (/usr/lib/karchy/sleep-anyway) goes past
# locks of the caller's own account alone. Stand-ins for logind, the menu,
# pkexec and everything that would act: nothing here sleeps or shows anything.
# Usage: tests/system-sleep-anyway.sh [checkout]   (default: this checkout)
root=${1:-$(cd "$(dirname "$0")/.." && pwd)}
fails=0
ok() { echo "ok   $1"; }
bad() { echo "FAIL $1"; fails=1; }
check() {
  local name=$1 want=$2 got=$3
  if [[ $got == "$want" ]]; then ok "$name"; else bad "$name: got [$got], want [$want]"; fi
}

stubs=$(mktemp -d)
trap 'rm -rf "$stubs"' EXIT
unset WAYLAND_DISPLAY DISPLAY DBUS_SESSION_BUS_ADDRESS
export KARCHY_PATH=$root LOG=$stubs/log XDG_CONFIG_HOME=$stubs/config HYPRLAND_INSTANCE_SIGNATURE=test
export PATH="$stubs:$root/bin:$PATH" LANG=C.UTF-8 LC_ALL=C.UTF-8 LANGUAGE=en
me=$(id -u)

# logind's locks are $LOCKS; the menu answers $ANSWER (nothing for Esc).
cat >"$stubs/systemd-inhibit" <<'STUB'
#!/bin/bash
[[ " $* " == *" --list "* ]] || { echo "inhibit $*" >>"$LOG"; exit 1; }
[[ -n ${NO_LOGIND:-} ]] && exit 1
echo "${LOCKS:-[]}"
STUB
cat >"$stubs/karchy-menu-select" <<'STUB'
#!/bin/bash
{ echo "prompt: $1"; shift; for row in "$@"; do [[ $row == -- ]] && break; echo "row: ${row#*	}"; done; } >>"$LOG"
[[ -n ${SECOND:-} && $(grep -c '^prompt' "$LOG") == 2 ]] && ANSWER=$SECOND
[[ -n $ANSWER ]] || exit 1
echo "$ANSWER"
STUB
cat >"$stubs/karchy-system-installing" <<'STUB'
#!/bin/bash
[[ $1 == "list" && -n ${INSTALLING:-} ]] || exit 1
echo "$INSTALLING"
STUB
printf '#!/bin/bash\n[[ -n ${OTHERS:-} ]] && echo "$OTHERS"\n' >"$stubs/karchy-system-signed-in"
printf '#!/bin/bash\necho "run: ${*: -1}" >>"$LOG"\n' >"$stubs/systemd-run"
for cmd in systemctl pkexec karchy-notification-send karchy-shell; do
  printf '#!/bin/bash\necho "%s $*" >>"$LOG"\n[[ ${FAIL:-} != "%s" ]]\n' "$cmd" "$cmd" >"$stubs/$cmd"
done
chmod +x "$stubs"/*

lock() { printf '{"who":"%s","uid":%s,"user":"u","pid":1,"comm":"c","what":"%s","why":"%s","mode":"block"}' "$1" "$2" "$3" "$4"; }
run() {
  : >"$LOG"
  "$root/bin/karchy-system" "$@" >/dev/null 2>&1
  echo "exit $?" >>"$LOG"
  cat "$LOG"
}
t3=$(lock "T3 Code" "$me" sleep "Agents are working")
music=$(lock Music "$me" sleep:idle "Unknown reason")
backup=$(lock Backup 0 sleep "Saving files")
install=$(lock karchy "$me" shutdown:sleep "Installing updates")
question=$'prompt: T3 Code is keeping the computer awake: Agents are working\nrow: Sleep anyway\tIts work pauses until the computer wakes\nrow: Cancel'

# --- the question ---
export ANSWER="" LOCKS="[$t3]"
check "Sleep names the app and why, and Esc leaves the computer awake" "$question"$'\nexit 130' "$(run sleep)"
check "…Cancel too" "$question"$'\nexit 130' "$(ANSWER=Cancel run sleep)"
check "Sleep anyway goes past it" "$question"$'\nrun: --past-apps\nexit 0' "$(ANSWER=$'Sleep anyway\tx' run sleep)"
check "Suspend asks the same" "$question"$'\nexit 130' "$(run suspend)"
check "Hibernate asks in its own words" $'row: Hibernate anyway\tIts work pauses until the computer wakes' "$(run hibernate | sed -n 2p)"
check "Restart doesn't ask: the app holds only sleep" $'run: --execute\nexit 0' "$(run reboot)"
check "nothing keeps it awake: no question" $'run: --execute\nexit 0' "$(LOCKS="[]" run sleep)"
check "a lock on idle alone doesn't stop Sleep" $'run: --execute\nexit 0' "$(LOCKS="[$(lock Video "$me" idle Playing)]" run sleep)"
check "no logind to ask: sleep is tried" $'run: --execute\nexit 0' "$(NO_LOGIND=1 run sleep)"
check "outside a desktop: no menu to ask in" $'run: --execute\nexit 0' "$(HYPRLAND_INSTANCE_SIGNATURE="" run sleep)"
check "an app that gave no reason" "prompt: Music is keeping the computer awake" "$(LOCKS="[$music]" run sleep | head -n 1)"
check "two apps" $'prompt: T3 Code and Music are keeping the computer awake\nrow: Sleep anyway\tTheir work pauses until the computer wakes' \
  "$(LOCKS="[$t3,$music,$t3]" run sleep | head -n 2)"
check "another account's lock says it asks for the password" \
  $'row: Sleep anyway\tIts work pauses until the computer wakes. Asks for your password' "$(LOCKS="[$backup]" run sleep | sed -n 2p)"
check "the app's words stay on one line, cut when long" \
  "prompt: A B is keeping the computer awake: $(printf 'x%.0s' {1..59})…" \
  "$(LOCKS="[$(lock 'A\n\tB' "$me" sleep "$(printf 'x%.0s' {1..90})")]" run sleep | head -n 1)"

# --- with the other questions ---
check "an install and an app: both are asked, then it waits" \
  $'prompt: Installing updates\nprompt: T3 Code is keeping the computer awake: Agents are working\nrun: --after-installs-past-apps' \
  "$(ANSWER="Sleep when it's done" SECOND="Sleep anyway" INSTALLING="Installing updates" LOCKS="[$install,$t3]" run sleep | grep '^prompt\|^run')"
check "an install alone is the install's question only" "1" \
  "$(ANSWER="Sleep when it's done" INSTALLING="Installing updates" LOCKS="[$install]" run sleep | grep -c '^prompt')"
check "now anyway during an install already goes past the app" $'prompt: Installing updates\nrun: --anyway' \
  "$(ANSWER="Sleep now anyway" INSTALLING="Installing updates" LOCKS="[$install,$t3]" run sleep | grep '^prompt\|^run')"
check "after the install: past the app" "pkexec /usr/lib/karchy/sleep-anyway sleep" \
  "$(run sleep --after-installs-past-apps | grep '^pkexec')"

# --- going ahead ---
check "past the person's own app: root's helper, no password" $'pkexec /usr/lib/karchy/sleep-anyway sleep\nexit 0' "$(run sleep --past-apps)"
check "past another account's: logind asks for the password" $'systemctl hibernate --check-inhibitors=no\nexit 0' \
  "$(LOCKS="[$t3,$backup]" run hibernate --past-apps)"
check "…and a closed password prompt says nothing" $'systemctl sleep --check-inhibitors=no\nexit 0' \
  "$(FAIL=systemctl LOCKS="[$backup]" run sleep --past-apps)"
check "the app finished meanwhile: a plain sleep" $'systemctl sleep\nexit 0' "$(LOCKS="[]" run sleep --past-apps)"
check "an app that began after the question is named in the failure" \
  "karchy-notification-send -g system.power -u critical Sleep failed T3 Code is keeping the computer awake. Choose Sleep again to sleep anyway." \
  "$(FAIL=systemctl run sleep --execute | grep '^karchy-not')"
check "Sleep anyway that failed doesn't say to choose it again" \
  "karchy-notification-send -g system.power -u critical Sleep failed Could not go to sleep. Please try again." \
  "$(FAIL=pkexec run sleep --past-apps | grep '^karchy-not')"

# --- root's helper, run without root against the stand-ins
# (a copy with its PATH and its root check changed: the real one has no way in).
sed -e "s|^export PATH=/usr/bin\$|export PATH=$stubs:/usr/bin|" -e 's/^(( EUID == 0 ))/true/' \
  "$root/system/power/sleep-anyway" >"$stubs/helper"
chmod +x "$stubs/helper"
helper() {
  : >"$LOG"
  PKEXEC_UID=${AS-$me} "$stubs/helper" "$@" >/dev/null 2>&1
  echo "exit $?" >>"$LOG"
  cat "$LOG"
}
for how in sleep suspend hibernate; do
  check "helper: $how past the caller's own lock" "systemctl $how --check-inhibitors=no"$'\nexit 0' "$(helper "$how")"
done
check "helper: refuses an install's lock, the caller's own account's too" "exit 3" "$(LOCKS="[$t3,$install]" helper sleep)"
check "helper: refuses root's lock" "exit 3" "$(LOCKS="[$t3,$backup]" helper sleep)"
check "helper: refuses another account's lock" "exit 3" "$(AS=4242 helper sleep)"
check "helper: a lock on shutdown alone is not about sleep" $'systemctl sleep --check-inhibitors=no\nexit 0' \
  "$(LOCKS="[$(lock Disc 0 shutdown Burning)]" helper sleep)"
check "helper: refuses when logind can't say" "exit 1" "$(NO_LOGIND=1 helper sleep)"
check "helper: refuses a caller pkexec didn't name" "exit 2" "$(AS="" helper sleep)"
check "helper: refuses another command" "exit 2" "$(helper poweroff)"
check "helper: refuses a second argument" "exit 2" "$(helper sleep --force)"
if (( me != 0 )); then
  PKEXEC_UID=$me "$root/system/power/sleep-anyway" sleep >/dev/null 2>&1
  check "helper: refuses to run without root" 1 "$?"
fi

if (( fails )); then
  echo "system-sleep-anyway: FAILED"
  exit 1
fi
echo "system-sleep-anyway: ALL PASS"
