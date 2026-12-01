#!/bin/bash
# packaging/ci/promote on a made-up repository with a stand-in gh, clock and
# build: when rc and stable are due (from the last promotion, so a late run
# still promotes), which commit each takes, the versions, the gates (checks,
# the native build), the waiting issue, the release-hold veto and its 30-day
# reminder, manual runs, the first stable left to a person, and a real run
# that pushes the tag and starts release.yml.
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
cat >"$tmp/bin/gh" <<'GH'
#!/bin/bash
echo "$*" >>"$FAKE/calls"
case "$1 $2" in
  "release download") cat "$FAKE/history" 2>/dev/null || exit 1 ;;
  "issue list") cat "$FAKE/issues.json" 2>/dev/null || echo '[]' ;;
  "run list")
    while (($#)); do [[ $1 == --commit ]] && commit=$2; shift; done
    if [[ -f $FAKE/checks/$commit ]]; then printf '[{"conclusion":"%s"}]\n' "$(<"$FAKE/checks/$commit")"; else echo '[]'; fi
    ;;
  "issue view") cat "$FAKE/comments-$3" 2>/dev/null || true ;;
  "api "*) n=${2#*/issues/}; cat "$FAKE/labelled-${n%%/*}" 2>/dev/null || true ;;
esac
exit 0
GH
chmod +x "$tmp/bin/gh"
# The build gate's stand-in: a checkout with a file BROKEN doesn't build.
cat >"$tmp/bin/fake-build" <<'B'
#!/bin/bash
echo "building $*"
[[ ! -e BROKEN ]] || { echo "error: hyprland failed to build"; exit 1; }
B
chmod +x "$tmp/bin/fake-build"
export KARCHY_PROMOTE_BUILD=fake-build

T0=$(date -u -d 2026-11-01 +%s)
at() { date -u -d "@$((T0 + $1 * 86400))" +%FT%TZ; }

# The repository: the scripts under test, a Hyprland PKGBUILD, and a remote.
git init -q --bare "$tmp/origin.git"
git init -q -b main "$tmp/repo" && cd "$tmp/repo" || exit 1
git config user.name t && git config user.email t@t
git remote add origin "$tmp/origin.git"
mkdir -p packaging/ci packaging/pkgbuilds/hyprland
cp "$root/packaging/ci/promote" "$root/packaging/ci/issue" packaging/ci/
echo "pkgver=0.57.2" >packaging/pkgbuilds/hyprland/PKGBUILD
commit() { # commit NAME DAY [BROKEN]
  echo "$1" >>file
  if [[ ${3:-} == broken ]]; then touch BROKEN; else rm -f BROKEN; fi
  git add -A
  GIT_COMMITTER_DATE="$(at "$2")" GIT_AUTHOR_DATE="$(at "$2")" git commit -q -m "feat(x): $1"
  git rev-parse HEAD
}
tag() { # tag NAME COMMIT DAY [MESSAGE]
  GIT_COMMITTER_DATE="$(at "$3")" git tag -a "$1" "$2" -m "karchy" -m "${4:-by hand}"
}
c1=$(commit one 0)
c2=$(commit two 1)
c3=$(commit three 9)
c4=$(commit four 30)
git push -q origin main
for c in "$c1" "$c2" "$c3" "$c4"; do echo success >"$FAKE/checks/$c"; done
{ echo "$(at 1) $c2"; echo "$(at 9) $c3"; echo "$(at 30) $c4"; } >"$FAKE/history"
tag v0.1.0-rc.1 "$c1" 0
git tag repo-rc "$c1" && git tag repo-nightly "$c4"

promote() { KARCHY_NOW=$(awk -v t="$T0" -v d="$1" 'BEGIN { printf "%d", t + d * 86400 }') packaging/ci/promote "${@:2}" 2>&1; }

# --- No stable release yet ---------------------------------------------------
out=$(promote 5 auto --dry-run)
has "rc isn't due 5 days after the last rc" "$out" "rc: next due 2026-11-08, 7 days after v0.1.0-rc.1"
has "the first stable is left to a person" "$out" "stable: no stable release exists, and the first one is tagged by hand"
out=$(promote 10 auto --dry-run)
has "rc is due after 7 days, with what nightly held a week ago" "$out" "would tag v0.1.0-rc.2 on ${c2:0:7}"
out=$(promote 16 auto --dry-run)
has "a run 9 days late still promotes, the week-old commit" "$out" "would tag v0.1.0-rc.2 on ${c3:0:7}"
out=$(promote 3 rc --dry-run); status=$?
check "a manual run without a week-old nightly commit says so" "$status" 1
has "and how to choose one" "$out" "try --now or --commit"
out=$(promote 3 rc --now --dry-run)
has "--now takes what nightly holds now" "$out" "would tag v0.1.0-rc.2 on ${c4:0:7}"
out=$(promote 3 rc --commit "$c3" --dry-run)
has "--commit takes that commit" "$out" "would tag v0.1.0-rc.2 on ${c3:0:7}"
out=$(promote 40 stable --dry-run); status=$?
check "a manual stable run won't make the first stable" "$status" 1
has "it says how to tag it by hand" "$out" "the first one is tagged by hand (git tag -a v0.1.0"

# Gates.
echo failure >"$FAKE/checks/$c2"
out=$(promote 10 auto --dry-run)
has "failed checks stop it" "$out" "rc: ${c2:0:7} stopped: the checks workflow hasn't passed on ${c2:0:7}"
has "and open the waiting issue" "$out" "== issue (open, for maint): Promotion to rc is waiting"
hasnt "nothing is tagged" "$out" "would tag"
echo success >"$FAKE/checks/$c2"
git checkout -q -b broken "$c1"
b=$(commit broken 1 broken)
echo success >"$FAKE/checks/$b"
{ echo "$(at 1) $b"; } >"$FAKE/history.broken"
mv "$FAKE/history" "$FAKE/history.good" && mv "$FAKE/history.broken" "$FAKE/history"
out=$(promote 10 auto --dry-run)
has "a candidate whose Hyprland doesn't build is stopped" "$out" "don't build against today's Arch"
has "with the build's error in the issue" "$out" "error: hyprland failed to build"
mv "$FAKE/history.good" "$FAKE/history"
git checkout -q main

# Early: rc's Hyprland hasn't rebuilt for 24 hours.
broken() { echo '[{"number":3,"title":"Hyprland rebuild failed (rc)","createdAt":"'"$1"'","labels":[],"url":"u"}]' >"$FAKE/issues.json"; }
broken 2026-11-05T12:00:00Z
out=$(promote 6 auto --dry-run)
has "a day after rc's rebuild broke, rc is promoted early" "$out" "rc: its Hyprland hasn't rebuilt since 2026-11-05; promoting early"
has "with the newest nightly when none is a week old" "$out" "would tag v0.1.0-rc.2 on ${c4:0:7} (Promotion: early; what nightly holds now)"
broken 2026-11-06T12:00:00Z
out=$(promote 6.4 auto --dry-run)
has "not before 24 hours" "$out" "rc: next due 2026-11-08"
out=$(promote 12 auto --dry-run)
has "the week-old commit first when there is one" "$out" "would tag v0.1.0-rc.2 on ${c2:0:7} (Promotion: early; what nightly held 7 days ago)"
echo failure >"$FAKE/checks/$c2"
out=$(promote 12 auto --dry-run)
has "then the newest, when the week-old one is stopped" "$out" "would tag v0.1.0-rc.2 on ${c4:0:7} (Promotion: early; what nightly holds now)"
echo success >"$FAKE/checks/$c2"
rm -f "$FAKE/issues.json"

# The veto.
echo '[{"number":7,"title":"Hold: the installer","createdAt":"2026-11-01T00:00:00Z","labels":[{"name":"release-hold"}],"url":"u"}]' >"$FAKE/issues.json"
out=$(promote 10 auto --dry-run)
has "release-hold stops automatic promotions" "$out" "automatic promotions wait while an issue is labelled release-hold"
hasnt "nothing is tagged under a hold" "$out" "would tag"
echo "2026-11-01T00:00:00Z" >"$FAKE/labelled-7"
out=$(promote 31 auto --dry-run)
has "a hold of 30 days gets a reminder" "$out" "would remind #7 that the hold has lasted 30 days"
echo "earlier <!-- promote:hold-reminder -->" >"$FAKE/comments-7"
out=$(promote 32 auto --dry-run)
hasnt "only once" "$out" "would remind"
out=$(promote 10 rc --dry-run)
has "a manual run is the person's own choice: past the hold" "$out" "would tag v0.1.0-rc.2"
rm -f "$FAKE/issues.json"

# --- With a stable release ---------------------------------------------------
tag v0.1.0 "$c1" 0
c5=$(commit five 2)
echo success >"$FAKE/checks/$c5"
tag v0.2.0-rc.1 "$c2" 2 "Promotion: weekly"
git tag -f repo-rc "$c2" >/dev/null && git tag repo-stable "$c1"
out=$(promote 20 auto --dry-run)
has "stable waits a month" "$out" "stable: next due 2026-12-01, a month after v0.1.0"
out=$(promote 33 auto --dry-run)
has "stable takes the rc a week on rc, as its version" "$out" "would tag v0.2.0 on ${c2:0:7} (Promotion: monthly; v0.2.0-rc.1, on rc since 2026-11-03)"
has "and rc starts the next minor" "$out" "would tag v0.3.0-rc.1 on ${c3:0:7}"
first=$(grep -n 'would tag v0.2.0 ' <<<"$out" | cut -d: -f1) second=$(grep -n 'would tag v0.3.0-rc.1' <<<"$out" | cut -d: -f1)
check "stable before rc" "$((first < second))" 1

# A fast fix's tag doesn't move the calendar.
tag v0.2.0-rc.2 "$c5" 30 "Promotion: fast"
out=$(promote 33 auto --dry-run)
has "a fast rc tag doesn't reset rc's week" "$out" "rc: trying ${c3:0:7}"

# --- A real run ---------------------------------------------------------------
git tag -d v0.2.0-rc.2 >/dev/null
: >"$FAKE/calls"
out=$(promote 33 auto)
has "the tags are pushed" "$(git ls-remote --tags "$tmp/origin.git")" "refs/tags/v0.2.0"
has "rc too" "$(git ls-remote --tags "$tmp/origin.git")" "refs/tags/v0.3.0-rc.1"
has "release.yml is started on each" "$(cat "$FAKE/calls")" "workflow run release.yml --ref v0.2.0"
has "release.yml on rc's" "$(cat "$FAKE/calls")" "workflow run release.yml --ref v0.3.0-rc.1"
check "the tag says how it was made" "$(git tag --list --format='%(contents)' v0.2.0 | grep Promotion)" "Promotion: monthly"
check "and is the bot's" "$(git tag --list --format='%(taggername)' v0.2.0)" "github-actions[bot]"
out=$(promote 34 auto --dry-run)
has "the next day, rc isn't due" "$out" "rc: next due 2026-12-11"
has "nor stable" "$out" "stable: next due 2027-01-04"

echo "promote: $pass passed, $failures failed"
((failures == 0))
