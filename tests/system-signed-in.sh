#!/bin/bash
# Restart, shut down and sleep while someone else is signed in (D-201):
# karchy-system-signed-in names the other people from logind's sessions, and
# karchy-system asks before it closes anything, in one question with an
# install's (D-194). Stand-ins for loginctl, getent, the menu and everything
# that would act.
# Usage: tests/system-signed-in.sh [checkout]   (default: this checkout)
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
export KARCHY_PATH=$root LOG=$stubs/log SESSIONS=$stubs/sessions.json CLOSING=$stubs/closing
export PATH="$stubs:$root/bin:$PATH" LANG=C.UTF-8 LC_ALL=C.UTF-8 LANGUAGE=en
me=$(id -u)

cat >"$stubs/loginctl" <<'STUB'
#!/bin/bash
case $1 in
  list-sessions) cat "$SESSIONS" ;;
  show-session) grep -qx "$2" "$CLOSING" 2>/dev/null && echo closing || echo active ;;
esac
STUB
cat >"$stubs/getent" <<'STUB'
#!/bin/bash
case $2 in
  2001) echo "kid:x:2001:2001::/home/kid:/bin/bash" ;;
  2002) echo "adult:x:2002:2002:Alex Adult,,,:/home/adult:/bin/bash" ;;
  2003) echo "visitor:x:2003:2003: Sam :/home/visitor:/bin/bash" ;;
esac
STUB
chmod +x "$stubs"/*

sessions() {
  local list="" s
  for s in "$@"; do list+=${list:+,}$s; done
  echo "[$list]" >"$SESSIONS"
}
user() { printf '{"session":"%s","uid":%s,"user":"%s","seat":null,"leader":1,"class":"%s","tty":"tty3","idle":false,"since":null}' "$1" "$2" "$3" "${4:-user}"; }

# --- who is signed in ---
sessions "$(user 1 "$me" me)" "$(user 2 "$me" me manager)" "$(user c1 0 greeter greeter)"
got=$(karchy-system-signed-in); status=$?
check "only me, a manager and the login screen: nobody" "" "$got"
check "nobody: exit 1" 1 "$status"

sessions "$(user 1 "$me" me)" "$(user 3 2001 kid)" "$(user 4 2002 adult)" "$(user 5 2002 adult)" \
  "$(user 6 2002 adult manager)" "$(user 7 2003 visitor)"
check "others by full name, else account name, once each" $'kid\nAlex Adult\nSam' "$(karchy-system-signed-in)"
echo 7 >"$CLOSING"
check "a session closing after sign-out is nobody" $'kid\nAlex Adult' "$(karchy-system-signed-in)"
: >"$CLOSING"

# --- the question in karchy-system ---
# The menu answers with $ANSWER (a row's label, or nothing for Esc) and logs
# its prompt and rows; acting is logged, never done.
cat >"$stubs/karchy-menu-select" <<'STUB'
#!/bin/bash
{ echo "prompt: $1"; shift; for row in "$@"; do [[ $row == -- ]] && break; echo "row: ${row#*	}"; done; } >>"$LOG"
[[ -n $ANSWER ]] || exit 1
echo "$ANSWER"
STUB
cat >"$stubs/karchy-system-installing" <<'STUB'
#!/bin/bash
[[ -n $INSTALLING ]] || exit 1
echo "$INSTALLING"
STUB
cat >"$stubs/systemd-run" <<'STUB'
#!/bin/bash
echo "run: ${*: -1}" >>"$LOG"
STUB
# No app keeps the computer awake (tests/system-sleep-anyway.sh has those).
printf '#!/bin/bash\necho "[]"\n' >"$stubs/systemd-inhibit"
for cmd in karchy-notification-send systemctl; do
  printf '#!/bin/bash\necho "%s $*" >>"$LOG"\n' "$cmd" >"$stubs/$cmd"
done
chmod +x "$stubs"/*
export HYPRLAND_INSTANCE_SIGNATURE=test

run() {
  : >"$LOG"
  ANSWER=$1 INSTALLING=$2 "$root/bin/karchy-system" "$3" >/dev/null 2>&1
  echo "exit $?" >>"$LOG"
  cat "$LOG"
}

sessions "$(user 1 "$me" me)" "$(user 3 2001 kid)"
check "restart with kid signed in names kid and asks" \
  $'prompt: kid is still signed in to this computer\nrow: Restart anyway\tIf you restart now, they could lose unsaved work\nrow: Cancel\nexit 130' \
  "$(run "" "" reboot)"
check "Restart anyway goes ahead, no install wait" $'prompt: kid is still signed in to this computer\nrow: Restart anyway\tIf you restart now, they could lose unsaved work\nrow: Cancel\nrun: --execute\nexit 0' \
  "$(run $'Restart anyway\tIf you restart now, they could lose unsaved work' "" reboot)"
check "Cancel does nothing" $'prompt: kid is still signed in to this computer\nrow: Restart anyway\tIf you restart now, they could lose unsaved work\nrow: Cancel\nexit 130' \
  "$(run Cancel "" reboot)"
got=$(run "" "" sleep)
check "the power key's Sleep reads as Sleep" $'row: Sleep anyway\tTheir apps pause until the computer wakes' "$(grep -m1 '^row' <<<"$got")"
got=$(run "" "" logout)
check "signing out doesn't ask: it ends only my session" $'run: --execute\nexit 0' "$got"

sessions "$(user 1 "$me" me)" "$(user 3 2001 kid)" "$(user 4 2002 adult)"
check "two people" "prompt: kid and Alex Adult are still signed in to this computer" "$(run "" "" shutdown | head -n 1)"
sessions "$(user 1 "$me" me)" "$(user 3 2001 kid)" "$(user 4 2002 adult)" "$(user 7 2003 visitor)"
check "three people" "prompt: kid and 2 others are still signed in to this computer" "$(run "" "" shutdown | head -n 1)"

sessions "$(user 1 "$me" me)" "$(user 3 2001 kid)"
check "an install and kid: one question, the install's, naming kid" \
  $'prompt: Installing updates\nrow: Shut down when it\'s done\tWaits for it to finish. kid could lose unsaved work\nrow: Shut down now anyway\tStops it partway and asks for your password. kid could lose unsaved work\nrow: Cancel\nexit 130' \
  "$(run "" "Installing updates" shutdown)"
got=$(run "Shut down when it's done" "Installing updates" shutdown)
check "…when it's done waits for the install" "run: --after-installs" "$(grep -m1 '^run' <<<"$got")"
got=$(run "" "Installing updates" hibernate)
check "…sleep says they're still in" $'row: Hibernate when it\'s done\tWaits for it to finish. kid is still signed in\nrow: Hibernate now anyway\tPauses it and asks for your password. kid is still signed in' \
  "$(grep '^row' <<<"$got" | head -n 2)"

sessions "$(user 1 "$me" me)"
check "an install alone: D-194's question as it was" \
  $'prompt: Installing updates\nrow: Restart when it\'s done\tWaits for it to finish; nothing is stopped\nrow: Restart now anyway\tStops it partway, which can break apps or the system. Asks for your password\nrow: Cancel\nexit 130' \
  "$(run "" "Installing updates" reboot)"
check "nobody and nothing: no question" $'run: --execute\nexit 0' "$(run "" "" reboot)"

# --- restart to the firmware settings ---
# busctl stands in for logind: $FW is its answer to CanRebootToFirmwareSetup.
cat >"$stubs/busctl" <<'STUB'
#!/bin/bash
echo "s \"${FW:-yes}\""
STUB
chmod +x "$stubs/busctl"
check "firmware settings: goes ahead as a restart does" $'run: --execute\nexit 0' "$(run "" "" firmware-setup)"
check "firmware settings where logind asks for a password first" $'run: --execute\nexit 0' "$(FW=challenge run "" "" firmware-setup)"
check "firmware settings the firmware can't open: refused before anything closes" "exit 1" "$(FW=na run "" "" firmware-setup)"
got=$(FW=na "$root/bin/karchy-system" firmware-setup 2>&1 >/dev/null)
check "…with the reason" "A restart can't open the firmware settings on this computer. Press the firmware's key while it starts instead (often F2 or Delete)." "$got"
"$root/bin/karchy-system" firmware-setup --available && ok "--available: yes" || bad "--available: yes"
FW=na "$root/bin/karchy-system" firmware-setup --available && bad "--available: na" || ok "--available: na"
"$root/bin/karchy-system" reboot --available && bad "--available is firmware-setup's alone" || ok "--available is firmware-setup's alone"
sessions "$(user 1 "$me" me)" "$(user 3 2001 kid)"
check "firmware settings with kid signed in asks as Restart does" \
  $'prompt: kid is still signed in to this computer\nrow: Restart anyway\tIf you restart now, they could lose unsaved work\nrow: Cancel\nexit 130' \
  "$(run "" "" firmware-setup)"
sessions "$(user 1 "$me" me)"
check "firmware settings during an install asks as Restart does" \
  $'row: Restart when it\'s done\tWaits for it to finish; nothing is stopped' "$(run "" "Installing updates" firmware-setup | sed -n 2p)"

sessions "$(user 1 "$me" me)" "$(user 3 2001 kid)"
unset HYPRLAND_INSTANCE_SIGNATURE
check "outside a desktop: no menu to ask in" $'run: --execute\nexit 0' "$(run "" "" reboot)"

# --- apps still open after the close request (--execute) ---
# hyprctl answers with $CLIENTS; the desktop entry names org.test.Pad.
export HYPRLAND_INSTANCE_SIGNATURE=test XDG_DATA_HOME=$stubs/share XDG_DATA_DIRS=$stubs/none
mkdir -p "$stubs/share/applications"
printf '[Desktop Entry]\nName=Pad\n[Desktop Action new]\nName=New window\n' >"$stubs/share/applications/org.test.Pad.desktop"
cat >"$stubs/hyprctl" <<'STUB'
#!/bin/bash
[[ $1 == clients ]] && echo "$CLIENTS"
STUB
for cmd in karchy-hyprland-window-close-all karchy-osd karchy-state uwsm; do
  printf '#!/bin/bash\necho "%s $*" >>"$LOG"\n' "$cmd" >"$stubs/$cmd"
done
chmod +x "$stubs"/*
execute() {
  : >"$LOG"
  ANSWER=$1 CLIENTS=$2 "$root/bin/karchy-system" "$3" --execute >/dev/null 2>&1
  echo "exit $?" >>"$LOG"
  grep -v '^karchy-hyprland-window-close-all\|^karchy-osd\|^karchy-state' "$LOG"
}
pad='{"class":"org.test.Pad","pid":10,"mapped":true}'
other='{"class":"term","pid":11,"mapped":true}'
check "every app closed: no question" $'systemctl reboot --no-wall\nexit 0' "$(execute "" "[]" reboot)"
check "firmware settings: the restart that opens them" $'systemctl reboot --firmware-setup --no-wall\nexit 0' "$(execute "" "[]" firmware-setup)"
# Cancel acts on nothing and says nothing (the detached unit ends cleanly).
check "an app kept its window: named, Cancel keeps the session" \
  $'prompt: Pad is still open\nrow: Restart anyway\tWork you haven\'t saved is lost\nrow: Cancel\tGo back to save your work\nexit 0' \
  "$(execute "" "[$pad,$pad]" reboot)"
check "…anyway goes on" $'prompt: Pad is still open\nrow: Sign out anyway\tWork you haven\'t saved is lost\nrow: Cancel\tGo back to save your work\nuwsm stop\nexit 0' \
  "$(execute $'Sign out anyway\tWork you haven\'t saved is lost' "[$pad]" logout)"
# Restart, not Shut down: shutting down goes through systemd-inhibit, which a CI runner has no logind for.
check "two apps, the class where no entry names it" "prompt: Pad and term are still open" "$(execute "" "[$pad,$other]" reboot | head -n 1)"

# --- now anyway (--anyway): the password before any window closes ---
# pkcheck stands in for polkit: $PK 0 is the password given, 1 the prompt
# closed. The command runs in the process that pkcheck was asked about.
cat >"$stubs/pkcheck" <<'STUB'
#!/bin/bash
echo "pkcheck $2 own=$(( $4 == PPID ? 1 : 0 ))" >>"$LOG"
exit "${PK:-0}"
STUB
chmod +x "$stubs/pkcheck"
anyway() {
  : >"$LOG"
  PK=$1 ANSWER=$2 CLIENTS=$3 "$root/bin/karchy-system" reboot --anyway >/dev/null 2>&1
  echo "exit $?" >>"$LOG"
  grep -v '^karchy-osd\|^karchy-state' "$LOG" | sed 's/ --wait$//'
}
check "anyway: the password, then the windows, then the restart" \
  $'pkcheck org.freedesktop.login1.reboot-ignore-inhibit own=1\nkarchy-hyprland-window-close-all\nsystemctl reboot --no-wall --check-inhibitors=no\nexit 0' \
  "$(anyway 0 "" "[]")"
check "anyway, the password prompt closed: no window closes" \
  $'pkcheck org.freedesktop.login1.reboot-ignore-inhibit own=1\nexit 0' \
  "$(anyway 1 "" "[$pad]")"
check "anyway, an app kept its window: Cancel stops the restart" \
  $'pkcheck org.freedesktop.login1.reboot-ignore-inhibit own=1\nkarchy-hyprland-window-close-all\nprompt: Pad is still open\nrow: Restart anyway\tWork you haven\'t saved is lost\nrow: Cancel\tGo back to save your work\nexit 0' \
  "$(anyway 0 "" "[$pad]")"
exit "$fails"
