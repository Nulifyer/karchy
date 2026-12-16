#!/bin/bash
# tools/checks on a made-up workflow: what it runs here and what it leaves
# to GitHub, a job stopping at its first failure, each job on a clean
# runner's environment with a home of its own, and the tree with its history
# and the changes not yet committed.
# Usage: tests/checks-local.sh [repo root]
set -uo pipefail
root=$(realpath "${1:-.}")
tool=$root/tools/checks
tmp=$(mktemp -d)
trap 'chmod -R u+rwX "$tmp" 2>/dev/null; rm -rf "$tmp" "$root/untracked-for-checks"' EXIT
pass=0 failures=0
check() { if [[ $2 == "$3" ]]; then pass=$((pass + 1)); else failures=$((failures + 1)); echo "FAIL: $1: got [$2] want [$3]"; fi; }

cat >"$tmp/checks.yml" <<'YAML'
name: checks
on: push
env:
  FROM_WORKFLOW: workflow
jobs:
  history:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
        with: { fetch-depth: 0 }
      - name: The history, origin/main and what isn't committed
        run: |
          git rev-parse HEAD >"$OUT_DIR/history-head"
          git rev-parse origin/main >"$OUT_DIR/history-upstream"
          git ls-files untracked-for-checks >"$OUT_DIR/history-untracked"
  tree:
    runs-on: ubuntu-latest
    env:
      FROM_JOB: job
      FROM_GITHUB: x${{ github.sha }}y
    steps:
      - uses: actions/checkout@v4
      - name: Prepare the runner
        run: sudo apt-get install -y something
      - run: sudo sysctl -w kernel.something=0
      - name: A copy of the tree, with its files listed by git
        env:
          FROM_STEP: step
        run: |
          [[ -f tools/checks && $PWD != "$REPO" ]] && git ls-files tools/checks >"$OUT_DIR/tree-files"
          echo "$FROM_WORKFLOW $FROM_JOB $FROM_STEP $FROM_GITHUB" >"$OUT_DIR/tree-env"
          echo "${XDG_CONFIG_HOME:-none} ${WAYLAND_DISPLAY:-none} ${HOME##*/}" >"$OUT_DIR/tree-session"
          echo hi >"$HOME/written"
  stops:
    runs-on: ubuntu-latest
    steps:
      - name: Fails
        run: echo broken; exit 3
      - name: Never runs
        run: touch "$OUT_DIR/stops-ran"
  main-only:
    if: github.ref == 'refs/heads/main'
    runs-on: ubuntu-latest
    steps:
      - run: touch "$OUT_DIR/main-only-ran"
YAML

out=$tmp/out
list=$("$tool" --workflow "$tmp/checks.yml" --out "$out" --list)
check "every job is listed" "$(grep -cE '^(history|tree|stops)$' <<<"$list")" 3
check "an unnamed step goes by its command" "$(grep -c 'sudo sysctl' <<<"$list")" 1
check "a step that prepares the runner is left to CI" "$(grep -c '^  tree: Prepare the runner (prepares the runner)$' <<<"$list")" 1
check "a job with a condition is left to CI" "$(grep -c '^  main-only: the whole job' <<<"$list")" 1
check "the job's own steps are listed" "$(grep -c '^  A copy of the tree, with its files listed by git$' <<<"$list")" 1

# A runner's environment is clean, so the steps get the test's folders
# written into the workflow.
sed -i "s|\$OUT_DIR|$tmp|g; s|\"\$REPO\"|$root|g" "$tmp/checks.yml"
# An untracked file, left as it was.
touch "$root/untracked-for-checks"
# As the pre-push hook runs it in a linked worktree: git's own repository
# named in the environment.
head_before=$(git -C "$root" symbolic-ref -q HEAD || git -C "$root" rev-parse HEAD)
result=$(cd "$root" && XDG_CONFIG_HOME=/leak WAYLAND_DISPLAY=wayland-9 GIT_DIR="$(git -C "$root" rev-parse --absolute-git-dir)" \
  "$tool" --workflow "$tmp/checks.yml" --out "$out")
status=$?
head_after=$(git -C "$root" symbolic-ref -q HEAD || git -C "$root" rev-parse HEAD)
rm -f "$root/untracked-for-checks"
check "a failed job fails the run" "$status" 1
check "...and is named with its step" "$(grep -c '^FAIL stops (.*): Fails$' <<<"$result")" 1
check "...with its output" "$(grep -c '^broken$' <<<"$result")" 1
check "a job stops at its first failure" "$([[ -e $tmp/stops-ran ]] && echo ran)" ""
check "a job with a condition doesn't run" "$([[ -e $tmp/main-only-ran ]] && echo ran)" ""
check "the other jobs pass" "$(grep -c '^ok   ' <<<"$result")" 2
check "the tree is at HEAD" "$(cat "$tmp/history-head" 2>/dev/null)" "$(git -C "$root" rev-parse HEAD)"
check "...with origin/main where the repository has it" "$(cat "$tmp/history-upstream" 2>/dev/null)" "$(git -C "$root" rev-parse origin/main 2>/dev/null)"
check "...and an untracked file staged" "$(cat "$tmp/history-untracked" 2>/dev/null)" "untracked-for-checks"
check "this checkout stays on its branch, run from a hook too" "$head_after" "$head_before"
check "a copy of the tree, a repository of its own" "$(cat "$tmp/tree-files" 2>/dev/null)" "tools/checks"
check "workflow, job and step env, GitHub's expressions taken out" "$(cat "$tmp/tree-env" 2>/dev/null)" "workflow job step xy"
check "none of the desktop session, and a home of its own" "$(cat "$tmp/tree-session" 2>/dev/null)" "none none tree.home"
check "...which is the job's, not yours" "$(cat "$out/tree.home/written" 2>/dev/null)" "hi"

echo "checks-local: $pass passed, $failures failed"
((failures == 0))
