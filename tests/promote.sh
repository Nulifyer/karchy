#!/bin/bash
# packaging/ci/promote on a made-up repository with a stand-in gh and clock
# (D-228): the first stable left to a person, which commit stable takes (what
# nightly's newest, once unchanged for 7 days; a push restarts them), what stable
# holds, the next patch version, the checks gate and its waiting issue, the
# release-hold veto, "promote now" (nightly's newest or a chosen commit, past
# the hold, never backwards), a real run that pushes the tag and starts
# release.yml, and issues matched by their author as well as their title.
# Usage: tests/promote.sh [repo root]
set -uo pipefail
root=$(realpath "${1:-.}")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
pass=0 failures=0
check() { if [[ $2 == "$3" ]]; then pass=$((pass + 1)); else failures=$((failures + 1)); printf 'FAIL: %s:\n--- got\n%s\n--- want\n%s\n' "$1" "$2" "$3"; fi; }
has() { if grep -qF -- "$3" <<<"$2"; then pass=$((pass + 1)); else failures=$((failures + 1)); printf 'FAIL: %s: no [%s] in:\n%s\n' "$1" "$3" "$2"; fi; }
hasnt() { if ! grep -qF -- "$3" <<<"$2"; then pass=$((pass + 1)); else failures=$((failures + 1)); printf 'FAIL: %s: [%s] in:\n%s\n' "$1" "$3" "$2"; fi; }

export FAKE=$tmp/fake GH_REPO=o/karchy GH_TOKEN=fake KARCHY_MAINTAINER=maint
mkdir -p "$FAKE/checks" "$tmp/bin"
export PATH="$tmp/bin:$PATH"
# Issues are $FAKE/issues.json: [{number, title, author: {login}, labels: [{name}]}].
cat >"$tmp/bin/gh" <<'GH'
#!/bin/bash
echo "$*" >>"$FAKE/calls"
args=("$@") author="" label="" jqf="" commit=""
for ((i = 0; i < ${#args[@]}; i++)); do
  case ${args[i]} in
    --author) author=${args[i + 1]} ;;
    --label) label=${args[i + 1]} ;;
    --jq) jqf=${args[i + 1]} ;;
    --commit) commit=${args[i + 1]} ;;
  esac
done
case "$1 $2" in
  "release download")
    if [[ " $* " == *" --pattern release "* ]]; then cat "$FAKE/release-$3" 2>/dev/null || exit 1
    else cat "$FAKE/history" 2>/dev/null || exit 1; fi
    ;;
  "issue list")
    out=$(cat "$FAKE/issues.json" 2>/dev/null || echo '[]')
    out=$(jq -c --arg a "$author" --arg l "$label" \
      'map(select(($a == "" or .author.login == $a) and ($l == "" or any(.labels[]; .name == $l))))' <<<"$out")
    if [[ -n $jqf ]]; then jq -r "$jqf" <<<"$out"; else echo "$out"; fi
    ;;
  "run list")
    if [[ -f $FAKE/checks/$commit ]]; then printf '[{"conclusion":"%s"}]\n' "$(<"$FAKE/checks/$commit")"; else echo '[]'; fi
    ;;
esac
exit 0
GH
chmod +x "$tmp/bin/gh"

T0=$(date -u -d 2026-11-01 +%s)
at() { date -u -d "@$((T0 + $1 * 86400))" +%FT%TZ; }

# The repository: the scripts under test, and a remote.
git init -q --bare "$tmp/origin.git"
git init -q -b main "$tmp/repo" && cd "$tmp/repo" || exit 1
git config user.name t && git config user.email t@t
git remote add origin "$tmp/origin.git"
mkdir -p packaging/ci
cp "$root/packaging/ci/promote" "$root/packaging/ci/issue" packaging/ci/
commit() { # commit NAME DAY
  echo "$1" >>file
  git add -A
  GIT_COMMITTER_DATE="$(at "$2")" GIT_AUTHOR_DATE="$(at "$2")" git commit -q -m "feat(x): $1"
  git rev-parse HEAD
}
tag() { # tag NAME COMMIT DAY
  GIT_COMMITTER_DATE="$(at "$3")" git tag -a "$1" "$2" -m "karchy" -m "by hand"
}
c1=$(commit one 0)
c2=$(commit two 1)
c3=$(commit three 9)
c4=$(commit four 30)
git push -q origin main
for c in "$c1" "$c2" "$c3" "$c4"; do echo success >"$FAKE/checks/$c"; done
{ echo "$(at 1) $c2"; echo "$(at 9) $c3"; echo "$(at 30) $c4"; } >"$FAKE/history"
tag v0.1.0-rc.1 "$c1" 0
git tag repo-nightly "$c4"

promote() { KARCHY_NOW=$(awk -v t="$T0" -v d="$1" 'BEGIN { printf "%d", t + d * 86400 }') packaging/ci/promote "${@:2}" 2>&1; }

# --- No stable release yet ---------------------------------------------------
out=$(promote 40 daily --dry-run); status=$?
check "the daily run without a stable release does nothing" "$status" 0
has "and says the first one is a person's" "$out" "no stable release exists: the first one is tagged by hand"
hasnt "nothing is tagged" "$out" "would tag"
out=$(promote 40 now --dry-run); status=$?
check "promote now won't make the first stable" "$status" 1
has "it says how to tag it by hand" "$out" "git tag -a v0.1.0"

# --- With a stable release ---------------------------------------------------
tag v0.1.0 "$c1" 0
git tag repo-stable "$c1"
out=$(promote 5 daily --dry-run)
has "4 days after nightly changed, stable waits" "$out" "nightly changed 4 day(s) ago (${c2:0:7}): stable takes it once nightly has been unchanged for 7 days"
hasnt "and nothing is tagged" "$out" "would tag"
out=$(promote 10 daily --dry-run)
has "a push during the week starts the 7 days again" "$out" "nightly changed 1 day(s) ago (${c3:0:7})"
hasnt "so the older commit is never taken" "$out" "would tag"
out=$(promote 16 daily --dry-run)
has "7 days unchanged, stable takes nightly's newest, as the next patch" "$out" "would tag v0.1.1 on ${c3:0:7} (Promotion: daily; nightly's newest, unchanged for 7 days)"
printf 'VERSION=0.1.1\nCHANNEL=stable\nCOMMIT=%s\n' "${c3:0:12}" >"$FAKE/release-repo-stable"
out=$(promote 16 daily --dry-run)
has "what stable holds is its release file's commit, when its tag lags" "$out" "stable already holds ${c3:0:7}"
hasnt "and nothing is tagged" "$out" "would tag"
rm "$FAKE/release-repo-stable"

# Versions: the newest stable by version, never a release candidate.
tag v0.1.9 "$c1" 0 && tag v0.1.10 "$c1" 0 && tag v0.2.0-rc.4 "$c1" 0
out=$(promote 16 daily --dry-run)
has "after v0.1.10 comes v0.1.11, and an rc tag doesn't count" "$out" "would tag v0.1.11 on ${c3:0:7}"
git tag -d v0.1.9 v0.1.10 v0.2.0-rc.4 >/dev/null

# The gate.
echo failure >"$FAKE/checks/$c3"
out=$(promote 16 daily --dry-run); status=$?
check "failed checks don't fail the daily run" "$status" 0
has "they stop the promotion" "$out" "stopped: the checks workflow hasn't passed on ${c3:0:7}"
has "and open the waiting issue" "$out" "== issue (open, for maint): Promotion to stable is waiting"
has "which names the candidate and the version" "$out" "stable was due to take ${c3:0:7} (nightly's newest, unchanged for 7 days) as v0.1.1, and its checks workflow has not passed"
has "what it means" "$out" "- **What it means:** stable stays at v0.1.0."
has "and what to do next" "$out" "- **Next:** nothing, if main has a newer commit whose checks pass"
check "in four lines" "$(grep -c '^- \*\*' <<<"$out")" 4
hasnt "nothing is tagged" "$out" "would tag"
echo success >"$FAKE/checks/$c3"

# The veto.
echo '[{"number":7,"title":"Hold: the installer","author":{"login":"someone"},"labels":[{"name":"release-hold"}]}]' >"$FAKE/issues.json"
out=$(promote 16 daily --dry-run)
has "release-hold stops the daily promotion" "$out" "the daily promotion waits while an issue is labelled release-hold"
has "and names the issue" "$out" "held by #7 Hold: the installer"
hasnt "nothing is tagged under a hold" "$out" "would tag"

# Promote now: past the hold and the week.
out=$(promote 3 now --dry-run)
has "promote now takes what nightly holds now" "$out" "would tag v0.1.1 on ${c4:0:7} (Promotion: now; what nightly holds now)"
printf 'VERSION=x\nCHANNEL=nightly\nCOMMIT=%s\n' "${c3:0:12}" >"$FAKE/release-repo-nightly"
out=$(promote 3 now --dry-run)
has "what nightly holds is its release file's commit" "$out" "would tag v0.1.1 on ${c3:0:7}"
rm "$FAKE/release-repo-nightly"
out=$(promote 3 now --commit "$c2" --dry-run)
has "--commit takes that commit" "$out" "would tag v0.1.1 on ${c2:0:7} (Promotion: now; chosen in a manual run)"
rm -f "$FAKE/issues.json"
git checkout -q -b side "$c1"
side=$(commit side 2)
echo success >"$FAKE/checks/$side"
git checkout -q main
git tag -f repo-stable "$c2" >/dev/null
out=$(promote 3 now --commit "$side" --dry-run); status=$?
check "a commit that doesn't follow what stable holds is refused" "$status" 1
has "stable only moves forward" "$out" "doesn't follow ${c2:0:7}, which stable holds"
out=$(promote 3 now --commit "$c1" --dry-run); status=$?
check "an older commit of stable's is nothing to do" "$status:$(grep -c 'stable already holds' <<<"$out")" 0:1
echo failure >"$FAKE/checks/$c3"
out=$(promote 3 now --commit "$c3" --dry-run); status=$?
check "promote now with failed checks fails the run" "$status" 1
echo success >"$FAKE/checks/$c3"
git tag -f repo-stable "$c1" >/dev/null

# --- A real run ---------------------------------------------------------------
# The waiting issue: the bot's, and a stranger's issue with the same title.
cat >"$FAKE/issues.json" <<'J'
[{"number":30,"title":"Promotion to stable is waiting","author":{"login":"stranger"},"labels":[]},
 {"number":31,"title":"Promotion to stable is waiting","author":{"login":"github-actions[bot]"},"labels":[]}]
J
: >"$FAKE/calls"
out=$(promote 16 daily)
has "the tag is pushed" "$(git ls-remote --tags "$tmp/origin.git")" "refs/tags/v0.1.1"
has "release.yml is started on it" "$(cat "$FAKE/calls")" "workflow run release.yml --ref v0.1.1"
check "the tag says how it was made" "$(git tag --list --format='%(contents)' v0.1.1 | grep Promotion)" "Promotion: daily"
check "and is the bot's" "$(git tag --list --format='%(taggername)' v0.1.1)" "github-actions[bot]"
has "the bot's waiting issue closes" "$(cat "$FAKE/calls")" "issue close 31"
hasnt "a stranger's issue with the same title is left alone" "$(cat "$FAKE/calls")" "issue close 30"
has "issues are looked up by author" "$(cat "$FAKE/calls")" "issue list --state open --author github-actions[bot]"
git tag -f repo-stable "$c3" >/dev/null
out=$(promote 37 daily --dry-run)
has "a later run takes the next patch" "$out" "would tag v0.1.2 on ${c4:0:7}"

# --- The gate release.yml asks before a tag publishes ----------------------------
gate() { packaging/ci/promote gate "$1" 2>&1; }
echo '[]' >"$FAKE/issues.json"
out=$(gate v0.1.1); status=$?
check "the bot's tag on a checked commit of main may publish" "$status" 0
has "and says so" "$out" "v0.1.1 may publish: ${c3:0:7} is on main and its checks passed"
tag v0.3.0 "$c4" 31
out=$(gate v0.3.0); status=$?
check "so may a tag made by hand on one" "$status" 0
echo '[{"number":7,"title":"Stable release 0.3.0","author":{"login":"someone"},"labels":[{"name":"release-hold"}]}]' >"$FAKE/issues.json"
out=$(gate v0.3.0); status=$?
check "an open release-hold issue stops a tag made by hand" "$status" 1
check "in one line that names the issue" "$out" "v0.3.0 is held by #7 Stable release 0.3.0"
out=$(gate v0.1.1); status=$?
check "and the bot's daily tag" "$status" 1
GIT_COMMITTER_DATE="$(at 31)" git tag -a v0.3.1 "$c4" -m "karchy 0.3.1" -m "Promotion: now"
out=$(gate v0.3.1); status=$?
check "a Promote now tag passes the hold" "$status" 0
echo '[]' >"$FAKE/issues.json"
echo failure >"$FAKE/checks/$c4"
out=$(gate v0.3.0); status=$?
check "a tag on a commit whose checks failed is refused" "$status" 1
check "with the reason" "$out" "the checks workflow has not passed on ${c4:0:7}, which v0.3.0 is on"
echo success >"$FAKE/checks/$c4"
git checkout -q -b off-main "$c1" && c5=$(commit elsewhere 32) && git checkout -q main
echo success >"$FAKE/checks/$c5"
tag v0.4.0 "$c5" 32
out=$(gate v0.4.0); status=$?
check "a tag on a commit that isn't on main is refused" "$status" 1
check "with the reason" "$out" "v0.4.0 is on ${c5:0:7}, which is not on main"
out=$(gate v9); status=$?
check "a tag that isn't a version is refused" "$status $out" "1 the tag v9 is not vX.Y.Z"
out=$(gate v9.9.9); status=$?
check "and one that doesn't exist" "$status $out" "1 there is no tag v9.9.9"

echo "promote: $pass passed, $failures failed"
((failures == 0))
