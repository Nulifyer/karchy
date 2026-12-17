#!/bin/bash
# What karchy update does when a step doesn't go as planned, from the
# script's own functions run as the script runs them (errexit, its ERR trap),
# against stand-ins for sudo, paru, karchy-migrate and the notification
# commands. No package, password or notification of this computer is touched.
#   - an AUR package that fails to build: the step says so, the update goes on
#     and its summary and the Updates window's message name it
#   - sudo's approval gone in the middle: the next step that needs it asks
#     again, with a notification and the window's password step, and the
#     computer's migrations run on the new approval instead of waiting
# Usage: tests/update-steps.sh [repo root]
set -uo pipefail
root=$(realpath "${1:-.}")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
pass=0 failures=0
check() { if [[ $2 == "$3" ]]; then pass=$((pass + 1)); else failures=$((failures + 1)); printf 'FAIL: %s:\n--- got\n%s\n--- want\n%s\n' "$1" "$2" "$3"; fi; }
unset WAYLAND_DISPLAY HYPRLAND_INSTANCE_SIGNATURE DISPLAY NO_COLOR
export KARCHY_PATH=$root XDG_CONFIG_HOME=$tmp/config

# ---------------------------------------------------------------- stand-ins
# Each writes what it was asked to $tmp/log. $tmp/approval is sudo's
# approval; $tmp/answer is what the person does at its prompt (right, wrong
# three times, or closed); $tmp/paru-exit is how paru ends.
mkdir -p "$tmp/bin"
export UPDATE_TEST=$tmp
cat >"$tmp/bin/sudo" <<'EOF'
#!/bin/bash
t=$UPDATE_TEST
case "$*" in
  "-n -v" | "-n true") [[ -e $t/approval ]] ;;
  "-v")
    [[ -e $t/approval ]] && exit 0
    echo "prompt while the window's step is $(jq -r .stepId "$t/update.json")" >>"$t/log"
    case $(cat "$t/answer") in
      right) touch "$t/approval" ;;
      wrong) echo "sudo: 3 incorrect password attempts" >&2; exit 1 ;;
      *) exit 1 ;;
    esac
    ;;
  *)
    [[ -e $t/approval ]] || { echo "sudo asked by itself: $*" >>"$t/log"; exit 1; }
    echo "sudo $*" >>"$t/log"
    ;;
esac
EOF
cat >"$tmp/bin/paru" <<'EOF'
#!/bin/bash
echo "paru $* (SNAP_PAC_SKIP=${SNAP_PAC_SKIP:-})" >>"$UPDATE_TEST/log"
exit "$(cat "$UPDATE_TEST/paru-exit")"
EOF
cat >"$tmp/bin/karchy-notification-send" <<'EOF'
#!/bin/bash
(IFS='|'; echo "notification $*") >>"$UPDATE_TEST/log"
EOF
cat >"$tmp/bin/karchy-shell" <<'EOF'
#!/bin/bash
(IFS='|'; echo "shell $*") >>"$UPDATE_TEST/log"
EOF
# As karchy-migrate has it: the computer's part only on an approval that is
# there, the person's own either way.
cat >"$tmp/bin/karchy-migrate" <<'EOF'
#!/bin/bash
t=$UPDATE_TEST
case "$*" in
  "status --machine") cat "$t/machine-status" ;;
  run)
    if grep -q '^pending ' "$t/machine-status"; then
      if sudo -n true; then echo "done machine/1-computer.sh"; else echo "waiting machine/1-computer.sh"; fi
    fi
    echo "done 2-home.sh"
    ;;
esac
EOF
cat >"$tmp/bin/karchy-package-retire" <<'EOF'
#!/bin/bash
exit 0
EOF
# The renewal's wait: one round, which says what it holds open.
cat >"$tmp/bin/sleep" <<'EOF'
#!/bin/bash
held=""
for fd in $UPDATE_TEST_FDS; do [[ -e /proc/$$/fd/$fd ]] && held+=" $fd"; done
echo "renewal waits $*, holding${held:- nothing of the run}" >>"$UPDATE_TEST/log"
exit 1
EOF
chmod +x "$tmp/bin/"*
export PATH=$tmp/bin:$root/bin:$PATH

# The functions, as karchy-update defines them, and its summary's lines.
fns=$(awk '/^(say|step|note|good|warn|fail|notes_url|write_state|step_state|run_migrations|ask_password|keep_approval|approve_again|approve_migrations|need_approval|update_aur)\(\) \{/,/^}/' "$root/bin/karchy-update")
summary=$(awk '/^# -+ summary$/ { on = 1 } on { print } on && /^write_state$/ { exit }' "$root/bin/karchy-update")
for name in update_aur approve_again approve_migrations need_approval ask_password keep_approval; do
  grep -q "^$name() {" <<<"$fns" || { echo "FAIL: karchy-update has no $name"; failures=$((failures + 1)); }
done
[[ -n $summary ]] || { echo "FAIL: karchy-update's summary wasn't found"; failures=$((failures + 1)); }
((failures == 0)) || { echo "update-steps: $pass passed, $failures failed"; exit 1; }

# One run of the update's code, as the script sets itself up: $1 is what to
# run. Prints what the terminal shows, then the run's result.
run() {
  # shellcheck disable=SC2034,SC2329 # read and called by karchy-update's own lines
  (
    set -euo pipefail
    eval "$fns"
    bold="" dim="" reset="" blue="" yellow="" green="" red=""
    state_dir=$tmp/state run_state=$tmp/update.json plan_only=false
    declare -A step_names=([password]="Waiting for your password" [packages]="System packages" [aur]="AUR packages" [desktop]="Desktop")
    run_step_id=aur run_step="AUR packages" run_result="" run_message="" run_message_id="" run_restart=false
    run_started=2026-12-16T10:00:00Z before=0.1.4 after="" keepalive=""
    assume_yes=false snap_skip=() paru_skip=() aur_failed=false failed_migrations=()
    held_line="" needs_restart=false agent_skills_moved=()
    release_version() { echo 0.1.4; }
    exec {lock_fd}>"$tmp/lock" {inhibit_fd}>"$tmp/hold"
    export UPDATE_TEST_FDS="$lock_fd $inhibit_fd"
    trap 'echo "the update stopped at: $BASH_COMMAND"' ERR
    trap 'echo "result: exit $? ${run_result:-none} id=${run_message_id} ${run_message}"' EXIT
    write_state
    eval "$1"
  ) 2>&1
}
log() { cat "$tmp/log" 2>/dev/null; : >"$tmp/log"; }
approved() { touch "$tmp/approval"; }
lost() { rm -f "$tmp/approval"; }
echo 0 >"$tmp/paru-exit"
echo right >"$tmp/answer"
: >"$tmp/machine-status"
: >"$tmp/log"

# ------------------------------------------------- an AUR package that fails
approved
check "AUR packages that build" "$(run 'update_aur; echo "aur_failed=$aur_failed"')" \
"      paru shows what changed in each AUR package's build files; review it before you continue
      ✓ AUR packages updated
aur_failed=false
result: exit 0 none id= "
check "paru is asked for the AUR updates" "$(log | grep '^paru')" "paru --color auto -Sua (SNAP_PAC_SKIP=)"

check "unattended, in the run's restore point" "$(run 'assume_yes=true snap_skip=(SNAP_PAC_SKIP=y) paru_skip=(--sudoflags --preserve-env=SNAP_PAC_SKIP); update_aur')" \
"      ✓ AUR packages updated
result: exit 0 none id= "
check "paru without questions" "$(log | grep '^paru')" "paru --sudoflags --preserve-env=SNAP_PAC_SKIP --color auto -Sua --noconfirm --skipreview (SNAP_PAC_SKIP=y)"

# paru ends with 1 when a package doesn't build: the step says so and the
# update reaches what comes after it.
echo 1 >"$tmp/paru-exit"
check "a package that doesn't build" "$(run 'update_aur; echo "the next step runs, aur_failed=$aur_failed"')" \
"      paru shows what changed in each AUR package's build files; review it before you continue
      ! Not every AUR package was updated; the next update tries them again.
the next step runs, aur_failed=true
result: exit 0 none id= "
log >/dev/null
check "the summary names it" "$(run 'aur_failed=true; eval "$summary"; echo "state: $(jq -r ".state, .messageId, .message" "$run_state" | paste -sd/)"')" \
"
✓ Update complete
  ! Not every AUR package was updated; the next update tries them again. (details above)
state: done/aurNotUpdated/Installed, but not every AUR package was updated; the next update tries them again.
result: exit 0 done id=aurNotUpdated Installed, but not every AUR package was updated; the next update tries them again."
check "a summary with nothing to name" "$(run 'eval "$summary"; echo "state: $(jq -r ".state, .messageId, .message" "$run_state" | paste -sd/)"')" \
"
✓ Update complete
state: done//
result: exit 0 done id= "
check "failed migrations are named first" "$(run 'aur_failed=true failed_migrations=(1-a.sh); eval "$summary" >/dev/null; echo "$run_message_id"' | head -n 1)" "migrationsFailed"
echo 0 >"$tmp/paru-exit"
log >/dev/null

# --------------------------------------------- the approval gone mid-update
# Still there: nothing is asked or announced, and a renewal that stopped
# starts again.
approved
check "approval that holds" "$(run 'approve_again; echo "approved=$?"')" "approved=0
result: exit 0 none id= "
check "its renewal starts again" "$(log)" "renewal waits 50, holding nothing of the run"

# Gone, and the password is typed again.
lost
check "approval that ran out" "$(run 'approve_again; echo "approved=$? step=$(jq -r .stepId "$run_state")"')" \
"      ! The update needs your password again to carry on.
approved=0 step=aur
result: exit 0 none id= "
check "said in a notification and the window, then taken back" "$(log)" \
"notification -u|critical|-g|update|--transient|The update needs your password|Type it in the update's window to carry on.|--exec|karchy-update|--focus
prompt while the window's step is password
shell -q|notifications|withdraw|The update needs your password
renewal waits 50, holding nothing of the run"

# Gone, and the prompt is closed or the password wrong three times.
lost; echo closed >"$tmp/answer"
check "a closed prompt" "$(run 'approve_again || echo "approved=$? step=$(jq -r .stepId "$run_state")"' | tail -n 2)" "approved=130 step=aur
result: exit 0 none id= "
echo wrong >"$tmp/answer"
check "three wrong passwords" "$(run 'approve_again || echo "approved=$?"' | tail -n 3)" "sudo: 3 incorrect password attempts
approved=1
result: exit 0 none id= "
check "no renewal without approval" "$(log | grep -c renewal)" "0"

# Before the system packages, which can't install without it.
echo closed >"$tmp/answer"
check "the packages step, prompt closed" "$(run 'need_approval; echo "pacman runs"' | tail -n 2)" \
"      The update stopped here: it can't go on without your password. Run karchy update again to finish.
result: exit 130 none id= "
echo wrong >"$tmp/answer"
check "the packages step, password wrong" "$(run 'need_approval; echo "pacman runs"' | tail -n 3)" \
"
✗ The password was wrong three times, so the update stopped. Run karchy update again to finish.
result: exit 1 failed id= The password was wrong three times, so the update stopped. Run karchy update again to finish."
echo right >"$tmp/answer"
check "the packages step, password typed" "$(run 'need_approval; echo "pacman runs"' | tail -n 2)" "pacman runs
result: exit 0 none id= "
log >/dev/null

# Before the AUR packages: paru's own sudo isn't left to ask unannounced.
lost; echo closed >"$tmp/answer"
check "AUR packages without the password" "$(run 'update_aur; echo "the next step runs, aur_failed=$aur_failed"')" \
"      ! The update needs your password again to carry on.
      ! Not every AUR package was updated; the next update tries them again.
the next step runs, aur_failed=true
result: exit 0 none id= "
check "paru is not run" "$(log | grep -c '^paru')" "0"
echo right >"$tmp/answer"
check "AUR packages on a new approval" "$(run 'update_aur' | sed -n 3p)" "      ✓ AUR packages updated"
check "paru runs after the prompt" "$(log | grep -E '^(prompt|paru)' | cut -d' ' -f1 | paste -sd' ')" "prompt paru"

# The computer's migrations: asked for only when one is pending, and run on
# the new approval.
lost
check "no migration of the computer's, no prompt" "$(run 'approve_migrations; run_migrations')" \
"      migration 2-home.sh
result: exit 0 none id= "
check "nothing was asked" "$(log)" ""
echo "pending machine/1-computer.sh" >"$tmp/machine-status"
check "the computer's migration runs on a new approval" "$(run 'approve_migrations; run_migrations')" \
"      ! The update needs your password again to carry on.
      migration machine/1-computer.sh
      migration 2-home.sh
result: exit 0 none id= "
lost; echo closed >"$tmp/answer"
check "without the password it waits, and the update says so" "$(run 'approve_migrations; run_migrations; echo "the update goes on"')" \
"      ! The update needs your password again to carry on.
      ! karchy has changes to finish on this computer. They wait for the next update.
      migration 2-home.sh
the update goes on
result: exit 0 none id= "
approved; log >/dev/null
check "approval that holds asks nothing" "$(run 'approve_migrations; run_migrations')" \
"      migration machine/1-computer.sh
      migration 2-home.sh
result: exit 0 none id= "
check "and announces nothing" "$(log | grep -cE '^(notification|prompt)')" "0"

echo "update-steps: $pass passed, $failures failed"
((failures == 0))
