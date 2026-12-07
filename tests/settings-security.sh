#!/bin/bash
# Settings › Security's fingerprints against stand-in fprintd, sudo and
# packages, with the PAM files in a temporary folder (nothing touches the
# real /etc or a reader):
#   - karchy-settings-security status lists the fingers with a print, none
#     without a reader or fprintd, and none, in time, from an fprintd that
#     hangs or finds no device;
#   - karchy-settings-security verify <finger> says match, no-match,
#     timeout or unavailable, and refuses anything but a finger's name;
#   - karchy-setup-security-fingerprint takes --finger and enrolls and
#     verifies that finger, named in its messages, step by counted step; the right index finger
#     with no argument; anything else is refused before it asks for anything;
#   - karchy-remove-security-fingerprint --finger deletes that finger alone
#     while others are left, and everything (PAM and the packages) with the
#     last one; a print fprintd didn't delete is a failure.
# Usage: tests/settings-security.sh [checkout]
root=${1:-$(cd "$(dirname "$0")/.." && pwd)}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
fails=0
unset KARCHY_PATH

check() { # <what> <condition...>
  local what=$1
  shift
  if "$@"; then
    echo "ok: $what"
  else
    echo "FAIL: $what"
    fails=$((fails + 1))
  fi
}

user=$(id -un)
mkdir -p "$tmp/bin" "$tmp/pam.d"

# Stand-ins. Each logs its arguments to $tmp/log. The prints are the lines of
# $tmp/prints; READER=no is a computer without one, LIST=hang an fprintd that
# doesn't answer, LIST=none one that finds no reader, KEEP=yes an
# fprintd-delete that deletes nothing; VERIFY=no-match, hang or fail an
# fprintd-verify that doesn't match, waits for a touch or refuses.
cat >"$tmp/bin/sudo" <<'EOF'
#!/bin/bash
[[ $1 == -v || $1 == -n ]] && exit 0
echo "sudo $*" >>"$LOG"
[[ $1 == /usr/lib/karchy/* ]] && exit 0
exec "$@"
EOF
cat >"$tmp/bin/karchy-hw-fingerprint" <<'EOF'
#!/bin/bash
[[ ${READER:-yes} == yes ]]
EOF
cat >"$tmp/bin/fprintd-list" <<'EOF'
#!/bin/bash
echo "fprintd-list $*" >>"$LOG"
case ${LIST:-} in
  hang) sleep 30 ;;
  none) echo "No devices available"; exit 1 ;;
esac
echo "found 1 devices"
echo "Device at /net/reactivated/Fprint/Device/0"
echo "Using device /net/reactivated/Fprint/Device/0"
if [[ ! -s $PRINTS ]]; then echo "User $1 has no fingers enrolled for Virtual reader."; exit 0; fi
echo "Fingerprints for user $1 on Virtual reader (press):"
n=0
while read -r finger; do echo " - #$n: $finger"; n=$((n + 1)); done <"$PRINTS"
EOF
cat >"$tmp/bin/fprintd-delete" <<'EOF'
#!/bin/bash
echo "fprintd-delete $*" >>"$LOG"
if [[ $2 == -f ]]; then
  [[ ${KEEP:-} == yes ]] || { grep -vx -- "$3" "$PRINTS" >"$PRINTS.new"; mv "$PRINTS.new" "$PRINTS"; }
  echo "Fingerprint $3 of user $1 deleted on Virtual reader"
else
  : >"$PRINTS"
  echo "Fingerprints of user $1 deleted on Virtual reader"
fi
EOF
cat >"$tmp/bin/fprintd-enroll" <<'EOF'
#!/bin/bash
echo "fprintd-enroll $*" >>"$LOG"
echo "Enrolling ${2:-right-index-finger} finger."
echo "Enroll result: enroll-stage-passed"
echo "Enroll result: enroll-stage-passed"
echo "Enroll result: enroll-completed"
EOF
cat >"$tmp/bin/fprintd-verify" <<'EOF'
#!/bin/bash
echo "fprintd-verify $*" >>"$LOG"
case ${VERIFY:-match} in
  match) echo "Verify result: verify-swipe-too-short (not done)"; echo "Verify result: verify-match (done)" ;;
  no-match) echo "Verify result: verify-no-match (done)"; exit 1 ;;
  hang) sleep 60 ;;
  fail) echo "VerifyStart failed: No enrolled prints"; exit 1 ;;
esac
EOF
cat >"$tmp/bin/karchy-apply-lock" <<'EOF'
#!/bin/bash
echo "karchy-apply-lock" >>"$LOG"
echo "auth sufficient pam_fprintd.so" >"$PAM/karchy-lock-fingerprint"
EOF
for tool in pacman busctl karchy-pkg-drop karchy-password-changed karchy-keyring karchy-secureboot karchy-system; do
  printf '#!/bin/bash\necho "%s $*" >>"$LOG"\n[[ %s == pacman || %s == busctl ]] && exit 1\nexit 0\n' "$tool" "$tool" "$tool" >"$tmp/bin/$tool"
done
printf '#!/bin/bash\nexit 1\n' >"$tmp/bin/karchy-pkg-missing"
# verify's 30 seconds, as 1.
mkdir -p "$tmp/fast"
printf '#!/bin/bash\nshift\nexec %s 1 "$@"\n' "$(command -v timeout)" >"$tmp/fast/timeout"
chmod +x "$tmp/fast/timeout"
chmod +x "$tmp/bin/"*

# The two commands that change things, with their PAM files and stored prints
# in the temporary folder.
for cmd in karchy-setup-security-fingerprint karchy-remove-security-fingerprint; do
  sed -e "s|/etc/pam.d/|$tmp/pam.d/|g" \
    -e "s|/var/lib/fprint/|$tmp/fprint/|g" \
    -e 's|"$KARCHY_PATH/bin/karchy-apply-lock"|karchy-apply-lock|' \
    "$root/bin/$cmd" >"$tmp/$cmd"
  chmod +x "$tmp/$cmd"
done

export LOG=$tmp/log PRINTS=$tmp/prints PAM=$tmp/pam.d
export PATH="$tmp/bin:$root/bin:$PATH"
fresh() { # <finger>...
  rm -f "$LOG"
  printf '%s\n' "$@" | grep -v '^$' >"$PRINTS"
  printf 'auth include system-login\n' >"$PAM/polkit-1"
  printf 'auth include system-auth\n' >"$PAM/sudo"
  rm -f "$PAM/karchy-lock-fingerprint"
  mkdir -p "$tmp/fprint/$user"
}

# --- status ---------------------------------------------------------------
fingers() { "$root/bin/karchy-settings-security" status | jq -c '.fingerprint.fingers'; }

fresh right-index-finger left-thumb
check "status lists the fingers with a print" [ "$(fingers)" = '["left-thumb","right-index-finger"]' ]
fresh
check "status lists none when there are no prints" [ "$(fingers)" = '[]' ]
fresh right-index-finger
check "status lists none without a reader" [ "$(READER=no fingers)" = '[]' ]
check "and doesn't ask fprintd then" bash -c "! grep -q fprintd-list '$LOG' 2>/dev/null"
check "status lists none when fprintd finds no reader" [ "$(LIST=none fingers)" = '[]' ]
start=$SECONDS
result=$(LIST=hang fingers)
check "status gives up on an fprintd that hangs" [ "$result" = '[]' ]
check "within a few seconds" [ $((SECONDS - start)) -lt 10 ]

# --- verify ---------------------------------------------------------------
security=$root/bin/karchy-settings-security
check "verify says match, after a touch it asked to repeat" [ "$("$security" verify left-thumb)" = match ]
check "verifies that finger as the user, without sudo" grep -qx "fprintd-verify -f left-thumb $user" "$LOG"
check "verify says no-match" [ "$(VERIFY=no-match "$security" verify left-thumb)" = no-match ]
check "verify says unavailable when fprintd refuses" [ "$(VERIFY=fail "$security" verify left-thumb)" = unavailable ]
result=$(VERIFY=hang PATH="$tmp/fast:$PATH" "$security" verify left-thumb)
check "verify says timeout when nothing touches the sensor" [ "$result" = timeout ]
"$security" verify right-pinky >/dev/null 2>&1
check "verify refuses a finger fprintd doesn't have" [ $? = 1 ]
"$security" verify >/dev/null 2>&1
check "verify refuses no finger" [ $? = 1 ]

# --- setup ----------------------------------------------------------------
setup="$tmp/karchy-setup-security-fingerprint"
for bad in "--finger" "--finger right-toe" "--finger right-index-finger extra" "right-thumb"; do
  fresh
  # shellcheck disable=SC2086 # the words are the arguments
  "$setup" $bad >"$tmp/out" 2>&1
  code=$?
  check "setup refuses '$bad'" [ "$code" = 1 ]
  check "before it asks for anything ($bad)" bash -c "[[ ! -s '$LOG' ]] && grep -q Usage '$tmp/out'"
done

fresh
"$setup" --finger right-thumb >"$tmp/out" 2>&1
check "setup --finger enrolls and verifies" [ $? = 0 ]
check "enrolls that finger" grep -qx "sudo fprintd-enroll -f right-thumb $user" "$LOG"
check "verifies that finger" grep -qx "fprintd-verify -f right-thumb" "$LOG"
check "names the finger" grep -q "Let's set up your right thumb." "$tmp/out"
check "asks for that finger's touch" grep -q "sensor with your right thumb" "$tmp/out"
check "counts the steps" bash -c "grep -q 'Step 1 done' '$tmp/out' && grep -q 'Step 2 done' '$tmp/out'"
check "sets up polkit" grep -q pam_fprintd "$PAM/polkit-1"
check "and the lock screen" [ -f "$PAM/karchy-lock-fingerprint" ]

fresh
"$setup" >"$tmp/out" 2>&1
check "setup with no finger works as before" [ $? = 0 ]
check "with the right index finger" grep -qx "sudo fprintd-enroll -f right-index-finger $user" "$LOG"

# --- remove one -----------------------------------------------------------
remove="$tmp/karchy-remove-security-fingerprint"
fresh right-index-finger left-index-finger
"$setup" --finger left-index-finger >/dev/null 2>&1
rm -f "$LOG"
"$remove" --finger left-index-finger >"$tmp/out" 2>&1
check "removing one of two works" [ $? = 0 ]
check "deletes that finger alone" grep -qx "sudo env LC_ALL=C fprintd-delete $user -f left-index-finger" "$LOG"
check "the other stays" [ "$(cat "$PRINTS")" = right-index-finger ]
check "fingerprint stays set up" bash -c "grep -q pam_fprintd '$PAM/polkit-1' && [[ -f '$PAM/karchy-lock-fingerprint' ]]"
check "and fprintd stays installed" bash -c "! grep -q karchy-pkg-drop '$LOG'"
check "says which finger it removed" grep -q "left index finger is removed" "$tmp/out"

rm -f "$LOG"
"$remove" --finger right-index-finger >"$tmp/out" 2>&1
check "removing the last one works" [ $? = 0 ]
check "takes fingerprint out of polkit" bash -c "! grep -q pam_fprintd '$PAM/polkit-1'"
check "and the lock screen" [ ! -f "$PAM/karchy-lock-fingerprint" ]
check "and drops fprintd" grep -q "karchy-pkg-drop fprintd" "$LOG"
check "and says why" grep -q "That was your last fingerprint" "$tmp/out"

fresh right-index-finger left-index-finger
KEEP=yes "$remove" --finger left-index-finger >"$tmp/out" 2>&1
check "a print fprintd didn't delete is a failure" [ $? = 1 ]
fresh right-index-finger
LIST=none "$remove" --finger right-index-finger >"$tmp/out" 2>&1
check "so is an fprintd that can't list what is left" [ $? = 1 ]
check "which then removes nothing else" bash -c "! grep -q karchy-pkg-drop '$LOG'"
"$remove" --finger right-pinky >"$tmp/out" 2>&1
check "remove refuses a finger fprintd doesn't have" [ $? = 1 ]

if ((fails > 0)); then
  echo "settings-security: $fails failed"
  exit 1
fi
echo "settings-security: ok"
