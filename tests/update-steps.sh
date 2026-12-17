#!/bin/bash
# What karchy update does when a step doesn't go as planned, from the
# script's own functions run as the script runs them (errexit, its ERR trap),
# against a stand-in for paru. No package of this computer is touched.
#   - an AUR package that fails to build: the step says so, the update goes on
#     and its summary and the Updates window's message name it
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
# Each writes what it was asked to $tmp/log. $tmp/paru-exit is how paru ends.
mkdir -p "$tmp/bin"
export UPDATE_TEST=$tmp
cat >"$tmp/bin/paru" <<'EOF'
#!/bin/bash
echo "paru $* (SNAP_PAC_SKIP=${SNAP_PAC_SKIP:-})" >>"$UPDATE_TEST/log"
exit "$(cat "$UPDATE_TEST/paru-exit")"
EOF
cat >"$tmp/bin/karchy-package-retire" <<'EOF'
#!/bin/bash
exit 0
EOF
chmod +x "$tmp/bin/"*
export PATH=$tmp/bin:$root/bin:$PATH

# The functions, as karchy-update defines them, and its summary's lines.
fns=$(awk '/^(say|step|note|good|warn|fail|notes_url|write_state|step_state|update_aur)\(\) \{/,/^}/' "$root/bin/karchy-update")
summary=$(awk '/^# -+ summary$/ { on = 1 } on { print } on && /^write_state$/ { exit }' "$root/bin/karchy-update")
grep -q "^update_aur() {" <<<"$fns" || { echo "FAIL: karchy-update has no update_aur"; failures=$((failures + 1)); }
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
    declare -A step_names=([aur]="AUR packages")
    run_step_id=aur run_step="AUR packages" run_result="" run_message="" run_message_id="" run_restart=false
    run_started=2026-12-16T10:00:00Z before=0.1.4 after=""
    assume_yes=false snap_skip=() paru_skip=() aur_failed=false failed_migrations=()
    held_line="" needs_restart=false agent_skills_moved=()
    release_version() { echo 0.1.4; }
    trap 'echo "the update stopped at: $BASH_COMMAND"' ERR
    trap 'echo "result: exit $? ${run_result:-none} id=${run_message_id} ${run_message}"' EXIT
    write_state
    eval "$1"
  ) 2>&1
}
log() { cat "$tmp/log" 2>/dev/null; : >"$tmp/log"; }
echo 0 >"$tmp/paru-exit"
: >"$tmp/log"

# ------------------------------------------------- an AUR package that fails
check "AUR packages that build" "$(run 'update_aur; echo "aur_failed=$aur_failed"')" \
"      paru shows what changed in each AUR package's build files; review it before you continue
      ✓ AUR packages updated
aur_failed=false
result: exit 0 none id= "
check "paru is asked for the AUR updates" "$(log)" "paru --color auto -Sua (SNAP_PAC_SKIP=)"

check "unattended, in the run's restore point" "$(run 'assume_yes=true snap_skip=(SNAP_PAC_SKIP=y) paru_skip=(--sudoflags --preserve-env=SNAP_PAC_SKIP); update_aur')" \
"      ✓ AUR packages updated
result: exit 0 none id= "
check "paru without questions" "$(log)" "paru --sudoflags --preserve-env=SNAP_PAC_SKIP --color auto -Sua --noconfirm --skipreview (SNAP_PAC_SKIP=y)"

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

echo "update-steps: $pass passed, $failures failed"
((failures == 0))
