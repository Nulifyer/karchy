#!/bin/bash
# packaging/ci/popularity (D-338) without the network: in a made-up checkout
# with a local "origin", a stand-in for tools/catalog-popularity
# (KARCHY_POPULARITY_CMD) that changes the list the way a refresh would, or
# more than that, and a stand-in gh. A refresh that changes popularity alone
# and passes the checks is one commit of the list, pushed to main with
# checks started, also when main moved meanwhile; anything else opens the
# issue and leaves the list and main as they were.
# Usage: tests/popularity-ci.sh [repo root]
set -uo pipefail
# The issue's maintainer comes from GH_REPO below, not from the CI run's
# repository (GitHub Actions sets GITHUB_REPOSITORY_OWNER).
unset GITHUB_REPOSITORY_OWNER KARCHY_MAINTAINER
root=$(realpath "${1:-.}")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
pass=0 failures=0
check() { if [[ $2 == "$3" ]]; then pass=$((pass + 1)); else failures=$((failures + 1)); echo "FAIL: $1: got [$2] want [$3]"; fi; }

export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@localhost GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@localhost
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
unset GITHUB_ACTIONS GITHUB_RUN_ID GH_REPO GH_TOKEN KARCHY_POPULARITY_CMD KARCHY_POPULARITY_CHECKS
catalog=default/karchy/quick-install.json

# gh: records what it is asked; no issues exist.
mkdir -p "$tmp/bin"
cat >"$tmp/bin/gh" <<'GH'
#!/bin/bash
echo "gh $*" >>"$GH_CALLS"
case "$1 $2" in
  "issue list") echo "[]" ;;
  "workflow run") ;;
  *) exit 1 ;;
esac
GH
chmod +x "$tmp/bin/gh"
export GH_CALLS=$tmp/gh-calls

# The stand-in refresh: MODE says what it does to the list in the checkout.
cat >"$tmp/refresh.py" <<'PY'
import json, sys
mode = sys.argv[1]
path = 'default/karchy/quick-install.json'
catalog = json.load(open(path, encoding='utf-8'))
apps = catalog['apps']
if mode == 'fail':
    print('pkgstats: HTTP Error 503', file=sys.stderr)
    sys.exit(1)
if mode in ('change', 'drop', 'edit', 'conflict'):
    apps[1]['popularity'] = 12.5 if mode != 'conflict' else 99.0
    apps[2]['popularity'] = 0.031
if mode == 'drop':
    del apps[3]
if mode == 'edit':
    apps[4]['name'] += ' (new)'
open(path, 'w', encoding='utf-8').write(json.dumps(catalog, indent=2, ensure_ascii=False) + '\n')
print(f'popularity from pkgstats, 202512 to 202611, for {len(apps)} entries')
PY

fresh() {
  rm -rf "$tmp/origin.git" "$tmp/co" && : >"$GH_CALLS"
  git init --quiet --bare --initial-branch=main "$tmp/origin.git"
  mkdir -p "$tmp/co"
  (cd "$root" && cp --parents packaging/ci/popularity packaging/ci/issue tools/catalog-popularity "$catalog" "$tmp/co/")
  git -C "$tmp/co" init --quiet --initial-branch=main
  git -C "$tmp/co" add -A && git -C "$tmp/co" commit --quiet -m start
  git -C "$tmp/co" remote add origin "$tmp/origin.git"
  git -C "$tmp/co" push --quiet --set-upstream origin main
}
# run MODE [CHECKS] [options...]
run() {
  local mode=$1 checks=$2
  shift 2
  (cd "$tmp/co" && KARCHY_POPULARITY_CMD="python3 -I $tmp/refresh.py $mode" KARCHY_POPULARITY_CHECKS=$checks \
    packaging/ci/popularity "$@" 2>&1)
}
pristine() { git -C "$tmp/co" diff --quiet HEAD -- "$catalog" && echo yes || echo no; }
app=$(python3 -I -c 'import json,sys; print(json.load(open(sys.argv[1]))["apps"][1]["id"])' "$root/$catalog")

# 1. Nothing changed: nothing to commit; a stale issue closes.
fresh
out=$(run same true --push); status=$?
check "same: ok" "$status" "0"
check "same: says so" "$(grep -c "no app's popularity changed" <<<"$out")" "1"
check "same: closes the issue" "$(grep -c "== issue (close): Quick install popularity didn't refresh" <<<"$out")" "1"
check "same: no commit" "$(git -C "$tmp/origin.git" log -1 --format=%s main)" "start"

# 2. Changed, no option: left in the checkout, what moved is shown.
out=$(run change true); status=$?
check "plain: ok" "$status" "0"
check "plain: list changed" "$(pristine)" "no"
check "plain: no commit" "$(git -C "$tmp/co" log -1 --format=%s)" "start"
check "plain: what moved" "$(grep -c "^- $app: .* -> 12.5$" <<<"$out")" "1"

# 3. --commit: one commit of the list, popularity lines alone.
fresh
out=$(run change true --commit); status=$?
check "commit: ok" "$status" "0"
check "commit: subject" "$(git -C "$tmp/co" log -1 --format=%s)" "chore(quick-install): app popularity follows Arch's pkgstats to November 2026"
check "commit: files" "$(git -C "$tmp/co" show --name-only --format= HEAD)" "$catalog"
check "commit: popularity lines only" "$(git -C "$tmp/co" show --format= HEAD | grep '^[-+] ' | grep -vc '"popularity": ')" "0"
check "commit: body names what moved" "$(git -C "$tmp/co" log -1 --format=%b | grep -c "^- $app: .* -> 12.5$")" "1"
check "commit: not pushed" "$(git -C "$tmp/origin.git" log -1 --format=%s main)" "start"
check "commit: subject passes the check" "$(cd "$root" && printf '%s\n' "$(git -C "$tmp/co" log -1 --format=%s)" | tools/commit-subjects --wording >/dev/null && echo ok)" "ok"

# 4. A refresh that drops or edits an app: refused, list restored.
for mode in drop edit; do
  fresh
  out=$(run "$mode" true --push); status=$?
  check "$mode: fails" "$status" "1"
  check "$mode: issue" "$(grep -c "== issue (open): Quick install popularity didn't refresh" <<<"$out")" "1"
  check "$mode: why" "$(grep -q 'more than popularity changed' <<<"$out" && echo said)" "said"
  check "$mode: list restored" "$(pristine)" "yes"
  check "$mode: nothing pushed" "$(git -C "$tmp/origin.git" log -1 --format=%s main)" "start"
done

# 5. A check fails: refused with its output.
fresh
out=$(run change 'echo "ranks: Firefox after Lynx"; false' --push); status=$?
check "checks: fail" "$status" "1"
check "checks: issue with the output" "$(grep -c 'Firefox after Lynx' <<<"$out")" "1"
check "checks: list restored" "$(pristine)" "yes"
check "checks: nothing pushed" "$(git -C "$tmp/origin.git" log -1 --format=%s main)" "start"

# 6. The tool fails (pkgstats down): refused with its error.
out=$(run fail true --push); status=$?
check "tool: fails" "$status" "1"
check "tool: error in the issue" "$(grep -c 'HTTP Error 503' <<<"$out")" "1"
check "tool: list restored" "$(pristine)" "yes"

# 7. The real checks pass on a refreshed list (node or bun for the search check).
if command -v node >/dev/null || command -v bun >/dev/null; then
  runner=$(command -v node || command -v bun)
  (cd "$root" && cp --parents tools/quick-install-search-check shell/plugins/quick-install/Search.js \
    shell/plugins/quick-install/Model.js shell/Commons/Words.js shell/Commons/Format.js tests/lib/qml-js.js bin/karchy-* "$tmp/co/")
  out=$(run change "tools/catalog-popularity --check && $runner tools/quick-install-search-check"); status=$?
  check "real checks: pass" "$status" "0"
  (cd "$tmp/co" && git checkout --quiet -- "$catalog")
fi

# 8. --push: on origin's main, and checks started there.
fresh
GH_TOKEN=x PATH=$tmp/bin:$PATH run change true --push >/dev/null; status=$?
check "push: ok" "$status" "0"
check "pushed" "$(git -C "$tmp/origin.git" log -1 --format=%s main)" "chore(quick-install): app popularity follows Arch's pkgstats to November 2026"
check "checks started" "$(grep -c '^gh workflow run checks.yml --ref main$' "$GH_CALLS")" "1"

# 9. main moved meanwhile: rebased onto it and pushed.
fresh
git clone --quiet "$tmp/origin.git" "$tmp/other" && echo more >"$tmp/other/README" &&
  git -C "$tmp/other" add README && git -C "$tmp/other" commit --quiet -m "docs: more" &&
  git -C "$tmp/other" push --quiet origin main && rm -rf "$tmp/other"
GH_TOKEN=x PATH=$tmp/bin:$PATH run change true --push >/dev/null
check "rebased" "$(git -C "$tmp/origin.git" log --format=%s main | paste -sd'|' -)" \
  "chore(quick-install): app popularity follows Arch's pkgstats to November 2026|docs: more|start"

# 10. main changed the same numbers meanwhile: nothing pushed, the issue says so.
fresh
git clone --quiet "$tmp/origin.git" "$tmp/other" &&
  (cd "$tmp/other" && python3 -I "$tmp/refresh.py" conflict >/dev/null) &&
  git -C "$tmp/other" commit --quiet -am "chore(quick-install): by hand" &&
  git -C "$tmp/other" push --quiet origin main && rm -rf "$tmp/other"
out=$(GH_TOKEN=x GH_REPO=test/karchy KARCHY_DRY_RUN=1 PATH=$tmp/bin:$PATH run change true --push); status=$?
check "conflict: fails" "$status" "1"
check "conflict: issue" "$(grep -c "== issue (open, for test): Quick install popularity didn't refresh" <<<"$out")" "1"
check "conflict: why" "$(grep -q "doesn't apply on it" <<<"$out" && echo said)" "said"
check "conflict: main as it was" "$(git -C "$tmp/origin.git" log -1 --format=%s main)" "chore(quick-install): by hand"
check "conflict: no checks" "$(grep -c 'workflow run' "$GH_CALLS")" "0"

echo "popularity-ci: $pass passed, $failures failed"
((failures == 0))
