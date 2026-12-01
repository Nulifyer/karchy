#!/bin/bash
# packaging/ci/clock-check (D-225) against a stand-in gh: a recent dispatched
# hyprland run keeps quiet or closes the "CI clock stopped" issue; an old one,
# or none, opens it assigned to the maintainer, or updates the one open.
# Usage: tests/clock-check.sh [repo root]
set -uo pipefail
root=$(realpath "${1:-.}")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
pass=0 failures=0
check() { if [[ $2 == "$3" ]]; then pass=$((pass + 1)); else failures=$((failures + 1)); echo "FAIL: $1: got [$2] want [$3]"; fi; }

# The stand-in: $FAKE/latest is the newest dispatched run's created_at (empty
# for none), $FAKE/issues the open issues as gh's JSON. Calls that change
# something are written to $FAKE/calls.
mkdir -p "$tmp/bin"
cat >"$tmp/bin/gh" <<'FAKE'
#!/bin/bash
case "$1 $2" in
  "api repos/"*)
    [[ $2 == "repos/owner/repo/actions/workflows/hyprland.yml/runs?event=workflow_dispatch&per_page=1" ]] ||
      { echo "stand-in: unexpected $2" >&2; exit 9; }
    latest=$(<"$FAKE/latest")
    [[ -z $latest ]] || echo "$latest"
    ;;
  "issue list") cat "$FAKE/issues" ;;
  "issue create" | "issue edit" | "issue close")
    args=("$@") out=""
    for ((i = 0; i < ${#args[@]}; i++)); do
      if [[ ${args[i]} == --body-file ]]; then
        out+=" --body-file <$(head -c 60 "${args[i + 1]}")>"; i=$((i + 1))
      else
        out+=" ${args[i]}"
      fi
    done
    echo "${out# }" >>"$FAKE/calls"
    [[ $2 == create ]] && echo "https://github.com/owner/repo/issues/7"
    ;;
  *) echo "stand-in: unexpected gh $*" >&2; exit 9 ;;
esac
FAKE
chmod +x "$tmp/bin/gh"
export FAKE=$tmp PATH=$tmp/bin:$PATH GH_REPO=owner/repo GH_TOKEN=x
export CLOCK_NOW
CLOCK_NOW=$(date -u -d 2026-12-01T12:00:00Z +%s)
none='[]'
open='[{"number":5,"title":"CI clock stopped"},{"number":6,"title":"Something else"}]'

run() { # latest issues -> output; calls in $tmp/calls
  printf '%s' "$1" >"$tmp/latest"
  printf '%s' "$2" >"$tmp/issues"
  : >"$tmp/calls"
  "$root/packaging/ci/clock-check"
}

out=$(run 2026-12-01T11:45:00Z "$none")
check "running: exit" $? 0
check "running: says so" "$out" "clock-check: the clock last started hyprland.yml 15 minute(s) ago"
check "running: nothing changed" "$(<"$tmp/calls")" ""

out=$(run 2026-12-01T11:45:00Z "$open")
check "back: closes" "$(<"$tmp/calls")" "issue close 5 --comment The clock runs again: it started hyprland.yml at 2026-12-01T11:45:00Z."

out=$(run 2026-12-01T08:30:00Z "$none")
check "stopped: exit" $? 0
check "stopped: says so" "$(head -n1 <<<"$out")" "clock-check: the clock hasn't started hyprland.yml since 2026-12-01T08:30:00Z (3 hours ago)"
check "stopped: opens, assigned" "$(<"$tmp/calls")" \
  "issue create --title CI clock stopped --body-file <The CI clock (\`tools/ci-clock\`) hasn't started \`hyprland.yml> --assignee owner"

out=$(run 2026-12-01T09:01:00Z "$none")
check "just under the limit" "$(<"$tmp/calls")" ""

out=$(run 2026-11-30T12:00:00Z "$open")
check "still stopped: updates the open one" "$(<"$tmp/calls")" \
  "issue edit 5 --body-file <The CI clock (\`tools/ci-clock\`) hasn't started \`hyprland.yml>"

out=$(run "" "$none")
check "never ran" "$(head -n1 <<<"$out")" "clock-check: the clock hasn't started hyprland.yml ever (no dispatched run of hyprland.yml exists)"
check "never ran: opens" "$(cut -d' ' -f1,2 "$tmp/calls")" "issue create"

out=$(CLOCK_ASSIGNEE=someone run "" "$none")
check "assignee" "$(grep -o -- '--assignee .*' "$tmp/calls")" "--assignee someone"

echo "clock-check: $pass passed, $failures failed"
((failures == 0))
