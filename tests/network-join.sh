#!/bin/bash
# karchy-network-profile join: who a joined Wi-Fi network is saved for (D-202).
# An administrator's is a profile for everyone, as before; a standard user's
# is theirs alone with an agent-owned password, and the service that keeps it
# is started first. nmcli, id, systemctl and uuidgen are stand-ins that log
# what they were asked; the real joins are tested in a VM against hostapd on
# mac80211_hwsim (.agents/DECISIONS.md D-202).
#   tests/network-join.sh [path to karchy-network-profile]
set -u
P=$(realpath "${1:-$(dirname "$0")/../bin/karchy-network-profile}")
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
fails=0
ok() { echo "ok   $1"; }
bad() { echo "FAIL $1"; fails=1; }
t() { local name=$1; shift; if "$@"; then ok "$name"; else bad "$name"; fi; }

mkdir "$T/bin"
cat >"$T/bin/id" <<'S'
#!/bin/bash
case "$1" in
  -un) echo "$FAKE_USER" ;;
  -Gn) echo "$FAKE_GROUPS" ;;
esac
S
cat >"$T/bin/uuidgen" <<'S'
#!/bin/bash
echo 11111111-2222-3333-4444-555555555555
S
cat >"$T/bin/systemctl" <<'S'
#!/bin/bash
echo "systemctl $*" >>"$LOG"
exit "${FAKE_AGENT_RC:-0}"
S
# connection show lists $FAKE_SAVED ("uuid" of the person's own KarchyTest
# profile, or nothing); connection up fails as $FAKE_UP says, in German
# unless it is run in the C locale, as NetworkManager's translations do (the
# session's LANG is German below).
cat >"$T/bin/nmcli" <<'S'
#!/bin/bash
locale=${LC_ALL:-${LC_MESSAGES:-${LANG:-C}}}
german() { [[ $locale == de_* ]]; }
if [[ " $* " == *" connection edit "* ]]; then
  echo "nmcli $* <<< $(head -n 1)" >>"$LOG"
  exit 0
fi
echo "nmcli $*" >>"$LOG"
case " $* " in
  *" -f UUID,TYPE connection show "*) [[ -z ${FAKE_SAVED:-} ]] || echo "$FAKE_SAVED:802-11-wireless" ;;
  *" -g 802-11-wireless.ssid connection show "*) echo KarchyTest ;;
  *" -g connection.permissions connection show "*) echo "user:kid" ;;
  *" connection up "*)
    case ${FAKE_UP:-ok} in
      secrets) if german; then echo "Fehler: Aktivierung der Verbindung ist fehlgeschlagen: Secrets wurden benötigt, aber nicht angegeben" >&2
        else echo "Error: Connection activation failed: Secrets were required, but not provided" >&2; fi; exit 4 ;;
      lost) echo "Error: Connection activation failed: The Wi-Fi network could not be found" >&2; exit 4 ;;
      noip) if german; then echo "Fehler: Aktivierung der Verbindung ist fehlgeschlagen: IP-Konfiguration konnte nicht reserviert werden (keine Adresse verfügbar, Zeitüberschreitung usw.)." >&2
        else echo "Error: Connection activation failed: IP configuration could not be reserved (no available address, timeout, etc.)." >&2; fi; exit 4 ;;
    esac
    ;;
esac
exit 0
S
chmod +x "$T/bin/"*
# The session's language is German: what nmcli says is matched in English.
export LOG=$T/log PATH=$T/bin:$(realpath "$(dirname "$0")/../bin"):$PATH LANG=de_DE.UTF-8

run() { # run <user> <groups> <stdin> <args...>: sets out, err, rc; the log is fresh
  local user=$1 groups=$2 input=$3
  shift 3
  : >"$LOG"
  out=$(printf '%s' "$input" | FAKE_USER=$user FAKE_GROUPS=$groups "$P" "$@" 2>"$T/err")
  rc=$?
  err=$(cat "$T/err")
}
logged() { grep -qF -- "$1" "$LOG"; }

run tester "tester wheel" $'secret-pw-1\n' join KarchyTest wpa
t "administrator: joined, prints the UUID" test "$rc:$out" = "0:11111111-2222-3333-4444-555555555555"
t "administrator: a profile for everyone (no permissions, password kept by NetworkManager)" \
  bash -c '! grep -qE "permissions|psk-flags" "$LOG"'
t "administrator: no agent is started" bash -c '! grep -q systemctl "$LOG"'
t "administrator: the password went through the editor's stdin" logged "connection edit uuid 11111111-2222-3333-4444-555555555555 <<< set 802-11-wireless-security.psk secret-pw-1"
t "the password is in no command line" bash -c '! grep -v "<<<" "$LOG" | grep -q secret-pw-1'
t "autoconnect is off until it connected, then on" bash -c 'grep -q "connection.autoconnect no" "$LOG" && tail -n 1 "$LOG" | grep -q "connection.autoconnect yes"'
t "owner says everyone" test "$(FAKE_USER=tester FAKE_GROUPS="tester wheel" "$P" owner)" = everyone

run kid "kid" $'secret-pw-1\n' join KarchyTest wpa
t "standard user: joined" test "$rc" = 0
t "standard user: the profile is theirs alone" logged "connection.permissions user:kid"
t "standard user: the password is agent-owned" logged "802-11-wireless-security.psk-flags 1"
t "standard user: the agent is started before the password is typed in" \
  bash -c 'test "$(grep -nE "systemctl --user start karchy-network-agent.service|connection edit" "$LOG" | head -n 1 | cut -d: -f2 | cut -d" " -f1)" = systemctl'
t "owner says me" test "$(FAKE_USER=kid FAKE_GROUPS="kid" "$P" owner)" = me

run kid "kid wheelbarrow" "" join Cafe open
t "an open network: no password asked, theirs alone, no agent" \
  bash -c 'test "$0" = 0 && grep -q "connection.permissions user:kid" "$LOG" && ! grep -qE "flags|systemctl|connection edit" "$LOG"' "$rc"

run kid "kid" $'secret-pw-1\n' join KarchyTest sae
t "WPA3 Personal: key-mgmt sae" logged "wifi-sec.key-mgmt sae"

run kid "kid" $'work-pw\n' join Work eap kid@example.edu example.edu
t "work Wi-Fi: the sign-in password is agent-owned, the certificate is checked" \
  bash -c 'grep -q "802-1x.password-flags 1" "$LOG" && grep -q "802-1x.domain-suffix-match example.edu" "$LOG" && grep -q "<<< set 802-1x.password work-pw" "$LOG"'

FAKE_UP=secrets run kid "kid" $'wrong-pw-1\n' join KarchyTest wpa
t "wrong password: exit 3 and one sentence" test "$rc:$err" = "3:Wrong password. Check it and try again."
t "wrong password: the new profile is removed" logged "connection delete uuid 11111111-2222-3333-4444-555555555555"

FAKE_UP=lost run kid "kid" $'secret-pw-1\n' join KarchyTest wpa
t "another failure: exit 2" test "$rc" = 2

FAKE_UP=noip run tester "tester wheel" $'secret-pw-1\n' join KarchyTest wpa
t "no address: exit 4, the network stays saved and its UUID is printed" \
  bash -c 'test "$0" = 4:11111111-2222-3333-4444-555555555555 && ! grep -q "connection delete" "$LOG" && grep -q "connection.autoconnect yes" "$LOG"' "$rc:$out"
t "no address: says so, not the password" bash -c '[[ $0 == *"no address"* && $0 != *password* ]]' "$err"

FAKE_SAVED=99999999-2222-3333-4444-555555555555 FAKE_UP=secrets run kid "kid" $'newer-pw-1\n' join KarchyTest wpa
t "their own saved network: the new password goes into it, no second profile" \
  bash -c 'grep -q "connection edit uuid 99999999-2222-3333-4444-555555555555 <<< set 802-11-wireless-security.psk newer-pw-1" "$LOG" && ! grep -q "connection add" "$LOG"'
t "their own saved network: kept when the password is refused" bash -c '! grep -q "connection delete" "$LOG"'

FAKE_AGENT_RC=1 run kid "kid" $'secret-pw-1\n' join KarchyTest wpa
t "no agent: refused before anything is saved" bash -c 'test "$0" = 2 && ! grep -q "connection add" "$LOG"' "$rc"

run kid "kid" $'short\n' join KarchyTest wpa
t "a password under 8 characters is refused" test "$rc:$err" = "2:A Wi-Fi password has 8 to 63 characters."

run kid "kid" $'secret-pw-1\n' join-hidden Hidden wpa
t "hidden network: marked hidden, theirs alone" bash -c 'grep -q "802-11-wireless.hidden yes" "$LOG" && grep -q "connection.permissions user:kid" "$LOG"'
run kid "kid" "" join-hidden Hidden eap
t "hidden network: only open or wpa" test "$rc" = 2

exit "$fails"
