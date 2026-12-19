#!/bin/bash
# tools/checks on a made-up workflow: what it runs here and what it leaves
# to GitHub, a job stopping at its first failure, each job on a clean
# runner's environment, and the tree with its history and the changes not
# yet committed. Run on a workstation, the jobs run in containers of their
# runners (the Ubuntu runner image, a job's own image) and that is checked
# too; run on a runner (GitHub, or tools/checks' own runner container), they
# run there directly, as tools/checks then runs them.
# Usage: tests/checks-local.sh [repo root]
set -uo pipefail
root=$(realpath "${1:-.}")
tool=$root/tools/checks
tmp=$(mktemp -d)
trap 'chmod -R u+rwX "$tmp" 2>/dev/null; rm -rf "$tmp" "$root/untracked-for-checks"' EXIT
pass=0 failures=0
check() { if [[ $2 == "$3" ]]; then pass=$((pass + 1)); else failures=$((failures + 1)); echo "FAIL: $1: got [$2] want [$3]"; fi; }
# What a job said: the steps report through their log, which is read here
# whether the job ran in a container or not.
said() { sed -n "s/^$2 //p" "$1" 2>/dev/null | head -n 1; }
direct=
[[ ${GITHUB_ACTIONS:-} == true ]] && direct=1

cat >"$tmp/checks.yml" <<'YAML'
name: checks
on: push
env:
  FROM_WORKFLOW: workflow
jobs:
  history:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v7
        with: { fetch-depth: 0 }
      - name: The history, origin/main and what isn't committed
        run: |
          echo "head $(git rev-parse HEAD)"
          echo "upstream $(git rev-parse origin/main)"
          echo "untracked $(git ls-files untracked-for-checks)"
  tree:
    runs-on: ubuntu-latest
    env:
      FROM_JOB: job
      FROM_GITHUB: x${{ github.sha }}y
    steps:
      - uses: actions/checkout@v7
      - name: Prepare the runner
        run: sudo true && echo "prepared yes"
      - name: A copy of the tree, with its files listed by git
        env:
          FROM_STEP: step
        run: |
          [[ -f tools/checks && $PWD != "$REPO" ]] && echo "files $(git ls-files tools/checks)"
          echo "env $FROM_WORKFLOW $FROM_JOB $FROM_STEP $FROM_GITHUB"
          echo "session ${XDG_CONFIG_HOME:-none} ${WAYLAND_DISPLAY:-none} $HOME"
          echo "ci ${CI:-none}"
          echo "user $(id -un)"
          echo hi >"$HOME/written"
  userns:
    runs-on: ubuntu-latest
    steps:
      - run: if unshare -r true 2>/dev/null; then echo "before yes"; else echo "before no"; fi
      - run: sudo sysctl -w kernel.apparmor_restrict_unprivileged_userns=0
      - run: if unshare -r true 2>/dev/null; then echo "after yes"; else echo "after no"; fi
  arch:
    runs-on: ubuntu-latest
    container: docker.io/library/archlinux:latest
    steps:
      - run: echo "system $(. /etc/os-release && echo "$ID") $(id -u)"
  stops:
    runs-on: ubuntu-latest
    steps:
      - name: Fails
        run: echo broken; exit 3
      - name: Never runs
        run: echo "ran yes"
  main-only:
    if: github.ref == 'refs/heads/main'
    runs-on: ubuntu-latest
    steps:
      - run: echo "ran yes"
YAML

out=$tmp/out
list=$("$tool" --workflow "$tmp/checks.yml" --out "$out" --list)
check "every job is listed" "$(grep -cE '^(history|tree|userns|arch|stops)( |$)' <<<"$list")" 5
check "an unnamed step goes by its command" "$(grep -c 'sudo sysctl' <<<"$list")" 1
check "a job with a condition is left to CI" "$(grep -c '^  main-only: the whole job' <<<"$list")" 1
check "the job's own steps are listed" "$(grep -c '^  A copy of the tree, with its files listed by git$' <<<"$list")" 1
if [[ -n $direct ]]; then
  check "on a runner, a step that prepares it is left to CI" "$(grep -c '^  tree: Prepare the runner (prepares the runner)$' <<<"$list")" 1
else
  check "a step that prepares the runner runs" "$(grep -c '^  Prepare the runner$' <<<"$list")" 1
  check "each job is listed with its image" "$(grep -c '^arch (in docker.io/library/archlinux:latest)$' <<<"$list") $(grep -c '^tree (in the Ubuntu runner image)$' <<<"$list")" "1 1"
fi

sed -i "s|\"\$REPO\"|$root|g" "$tmp/checks.yml"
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
check "a job stops at its first failure" "$(said "$out/stops.log" ran)" ""
check "a job with a condition doesn't run" "$([[ -e $out/main-only.log ]] && echo ran)" ""
check "the other jobs pass" "$(grep -c '^ok   ' <<<"$result")" 4
check "the tree is at HEAD" "$(said "$out/history.log" head)" "$(git -C "$root" rev-parse HEAD)"
check "...with origin/main where the repository has it" "$(said "$out/history.log" upstream)" "$(git -C "$root" rev-parse origin/main 2>/dev/null)"
check "...and an untracked file staged" "$(said "$out/history.log" untracked)" "untracked-for-checks"
check "this checkout stays on its branch, run from a hook too" "$head_after" "$head_before"
check "a copy of the tree, a repository of its own" "$(said "$out/tree.log" files)" "tools/checks"
check "workflow, job and step env, GitHub's expressions taken out" "$(said "$out/tree.log" env)" "workflow job step xy"
if [[ -n $direct ]]; then
  check "none of the desktop session, and a home of its own" "$(said "$out/tree.log" session)" "none none $out/tree.home"
  check "...which is the job's, not yours" "$(cat "$out/tree.home/written" 2>/dev/null)" "hi"
else
  check "the runner's environment, none of the desktop session's" "$(said "$out/tree.log" session)" "/home/runner/.config none /home/runner"
  check "...a runner's CI and user" "$(said "$out/tree.log" ci) $(said "$out/tree.log" user)" "true runner"
  check "a step that prepares the runner runs, with sudo" "$(said "$out/tree.log" prepared)" "yes"
  check "user namespaces are refused until AppArmor's switch is turned off, as on the runner" \
    "$(said "$out/userns.log" before) $(said "$out/userns.log" after)" "no yes"
  check "a job with a container runs in its image, as root" "$(said "$out/arch.log" system)" "arch 0"
fi

# ---- a repository of its own: the commit's checks, and one run at a time
# The checks asked of a commit are that commit's checks.yml, not the working
# tree's: another session's check, added and not yet committed, isn't asked
# of the commit being pushed.
repo=$tmp/repo
mkdir -p "$repo/tools" "$repo/.github/workflows"
cp "$tool" "$repo/tools/checks"
cp -R "$root/tools/checks.d" "$repo/tools/"
echo /out/ >"$repo/.gitignore"
as=(-c user.name=t -c user.email=t@example.invalid)
log=$repo/out/checks/only.log
workflow() {
  printf 'name: checks\non: push\njobs:\n  only:\n    runs-on: ubuntu-latest\n    steps:\n      - name: Says which\n        run: |\n          %s\n' "$1" >"$repo/.github/workflows/checks.yml"
}
workflow "echo 'which committed'"
git -C "$repo" init -q -b main
git -C "$repo" add -A
git -C "$repo" "${as[@]}" commit -q -m first
workflow "echo 'which working'; exit 1"
result=$("$repo/tools/checks" --commit HEAD 2>&1)
check "--commit runs the commit's own checks.yml" "$? $(said "$log" which)" "0 committed"
result=$("$repo/tools/checks" 2>&1)
check "...and the working tree's without it" "$? $(said "$log" which)" "1 working"
check "a commit without checks.yml is said" "$("$repo/tools/checks" --commit "$(git -C "$repo" "${as[@]}" commit-tree -m none "$(git -C "$repo" mktree </dev/null)")" 2>&1 | sed 's/^checks: [0-9a-f]* //')" "has no .github/workflows/checks.yml"

# A runner has no karchy installed: an installed karchy command isn't found
# in a job (a test gets karchy's commands from the tree). On a runner, its
# other programs are; in a runner container, only the runner's are.
mkdir "$tmp/installed"
printf '#!/bin/bash\n' >"$tmp/installed/karchy-made-up"
printf '#!/bin/bash\n' >"$tmp/installed/other-made-up"
chmod +x "$tmp/installed/"*
# shellcheck disable=SC2016 # the job's own shell expands it
workflow 'for c in karchy-made-up other-made-up; do command -v "$c" >/dev/null && echo "found $c"; done; true'
PATH="$tmp/installed:$PATH" "$repo/tools/checks" >/dev/null 2>&1
check "an installed karchy command is left out of a job's PATH" "$(sed -n 's/^found //p' "$log" | tr '\n' ' ')" "${direct:+other-made-up }"

# Two runs in one checkout (two sessions pushing): the second waits instead
# of emptying the folder the first is working in. The job waits for a file
# in its own folder, which is the same path in a container.
job=$repo/out/checks/only
# shellcheck disable=SC2016 # the job's own shell expands it
workflow 'touch started; for _ in $(seq 600); do [[ -e go ]] && exit 0; sleep 0.1; done; exit 1'
wait_for() { for _ in $(seq 600); do [[ -e $1 ]] && return 0; sleep 0.1; done; return 1; }
"$repo/tools/checks" >"$tmp/first.out" 2>&1 &
first=$!
wait_for "$job/started"
"$repo/tools/checks" >"$tmp/second.out" 2>&1 &
second=$!
for _ in $(seq 100); do grep -q waiting "$tmp/second.out" && break; sleep 0.1; done
check "a second run says it waits" "$(head -n 1 "$tmp/second.out")" "checks: another run is using out/checks; waiting for it to end"
touch "$job/go"
wait "$first"
check "the first run ends as it would alone" "$? $(tail -n 1 "$tmp/first.out")" "0 checks: all 1 jobs passed"
# The first run took its folder away; the second's job makes it again.
for _ in $(seq 600); do [[ ! -e $job/go && -e $job/started ]] && break; sleep 0.1; done
touch "$job/go"
wait "$second"
check "...and then the second runs" "$? $(tail -n 1 "$tmp/second.out")" "0 checks: all 1 jobs passed"

echo "checks-local: $pass passed, $failures failed"
((failures == 0))
