#!/bin/bash
# packaging/ci/titlebars daily (D-227) without the network, a container or a
# build: in a made-up checkout with a local "origin", a stand-in Arch version
# (KARCHY_ARCH_HYPRLAND), a stand-in try (KARCHY_TITLEBARS_TRY) and a
# stand-in gh. Arch's Hyprland inside the range: the titlebars are tried and
# a failure is an issue. A newer series that builds moves the range in one
# commit (_hyprland_below, pkgver's .karchy<n>), pushed to main with checks
# started, also when main moved meanwhile; one that doesn't build opens the
# "needs a change" issue and moves nothing.
# Usage: tests/titlebars-ci.sh [repo root]
set -uo pipefail
root=$(realpath "${1:-.}")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
pass=0 failures=0
check() { if [[ $2 == "$3" ]]; then pass=$((pass + 1)); else failures=$((failures + 1)); echo "FAIL: $1: got [$2] want [$3]"; fi; }

export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@localhost GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@localhost
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
unset GITHUB_ACTIONS GITHUB_RUN_ID GH_REPO GH_TOKEN
pkgbuild=packaging/pkgbuilds/karchy-hyprland-titlebars/PKGBUILD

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

# A made-up checkout with karchy's scripts and the PKGBUILD, and a bare
# origin it was pushed to.
fresh() {
  rm -rf "$tmp/origin.git" "$tmp/co" && : >"$GH_CALLS"
  git init --quiet --bare --initial-branch=main "$tmp/origin.git"
  mkdir -p "$tmp/co"
  (cd "$root" && cp --parents packaging/ci/titlebars packaging/ci/issue "$pkgbuild" "$tmp/co/")
  echo out/ >"$tmp/co/.gitignore"
  git -C "$tmp/co" init --quiet --initial-branch=main
  git -C "$tmp/co" add -A && git -C "$tmp/co" commit --quiet -m start
  git -C "$tmp/co" remote add origin "$tmp/origin.git"
  git -C "$tmp/co" push --quiet origin main
}
daily() { (cd "$tmp/co" && KARCHY_ARCH_HYPRLAND=$1 packaging/ci/titlebars daily "${@:2}" 2>&1); }
field() { sed -n "s/^$1=//p" "$2/$pkgbuild"; }
broken='echo "barDeco.cpp:12: error: no member named foo"; false'

fresh
min=$(field _hyprland_min "$tmp/co")
below=$(field _hyprland_below "$tmp/co")
pkgver=$(field pkgver "$tmp/co")
n=${pkgver##*.karchy}
inside="$min.9"
series=$(awk -F. '{ print $1 "." $2 }' <<<"$below")
newer="$series.1"
next=$(awk -F. '{ print $1 "." $2 + 1 }' <<<"$below")

# 1. Inside the range, it builds: nothing to do but close a failure.
out=$(KARCHY_TITLEBARS_TRY=true daily "$inside")
check "inside: builds" "$(tail -n 1 <<<"$out")" "titlebars: Hyprland $inside, in the range: they build"
check "inside: closes a failure" "$(grep -c "== issue (close): karchy's window titlebars don't build against Arch's Hyprland" <<<"$out")" "1"

# 2. Inside the range, it doesn't build: the issue, with the log, and a failed run.
out=$(KARCHY_TITLEBARS_TRY=$broken daily "$inside"); status=$?
check "inside broken: fails" "$status" "1"
check "inside broken: issue" "$(grep -c "== issue (open): karchy's window titlebars don't build against Arch's Hyprland" <<<"$out")" "1"
check "inside broken: log in it" "$(grep -c 'no member named foo' <<<"$out")" "1"
check "inside broken: nothing committed" "$(git -C "$tmp/co" log -1 --format=%s)" "start"

# 3. A newer series that builds, --commit: one commit moving the range.
out=$(KARCHY_TITLEBARS_TRY=true daily "$newer" --commit)
check "commit subject" "$(git -C "$tmp/co" log -1 --format=%s)" "feat(titlebars): window titlebars support Hyprland $series"
check "commit files" "$(git -C "$tmp/co" show --name-only --format= HEAD)" "$pkgbuild"
check "range moved" "$(field _hyprland_below "$tmp/co")" "$next"
check "karchy<n> up" "$(field pkgver "$tmp/co")" "${pkgver%.karchy*}.karchy$((n + 1))"
check "only those lines" "$(git -C "$tmp/co" show --format= HEAD | grep -c '^[-+][^-+]')" "4"
check "says so" "$(tail -n 1 <<<"$out" | cut -d' ' -f1-7)" "titlebars: Hyprland $newer: the range moved in"
check "nothing pushed" "$(git -C "$tmp/origin.git" log -1 --format=%s main)" "start"
# ... and the next run finds it in the range.
check "then in the range" "$(KARCHY_TITLEBARS_TRY=true daily "$newer" | tail -n 1)" "titlebars: Hyprland $newer, in the range: they build"

# 4. Builds, no --commit: the "ready" issue with the change, no commit.
fresh
out=$(KARCHY_TITLEBARS_TRY=true daily "$newer")
check "ready: no commit" "$(git -C "$tmp/co" log -1 --format=%s)" "start"
check "ready: issue" "$(grep -c "== issue (open): Hyprland $series is ready for karchy's titlebars" <<<"$out")" "1"
check "ready: the change in it" "$(grep -c "^+_hyprland_below=$next\|^-_hyprland_below=$below" <<<"$out")" "2"

# 5. Doesn't build: "needs a change", nothing moves, even with --push.
fresh
out=$(KARCHY_TITLEBARS_TRY=$broken daily "$newer" --push)
check "needs a change: issue" "$(grep -c "== issue (open): Hyprland $series needs a change for karchy's titlebars" <<<"$out")" "1"
check "needs a change: log" "$(grep -c 'no member named foo' <<<"$out")" "1"
check "needs a change: range stays" "$(field _hyprland_below "$tmp/co")" "$below"
check "needs a change: nothing pushed" "$(git -C "$tmp/origin.git" log -1 --format=%s main)" "start"

# 6. --push: on origin's main, and checks started there.
fresh
out=$(GH_TOKEN=x PATH=$tmp/bin:$PATH KARCHY_TITLEBARS_TRY=true daily "$newer" --push)
check "pushed" "$(git -C "$tmp/origin.git" log -1 --format=%s main)" "feat(titlebars): window titlebars support Hyprland $series"
check "checks started" "$(grep -c '^gh workflow run checks.yml --ref main$' "$GH_CALLS")" "1"

# 7. main moved meanwhile: rebased onto it and pushed.
fresh
git clone --quiet "$tmp/origin.git" "$tmp/other" && echo more >"$tmp/other/README" &&
  git -C "$tmp/other" add README && git -C "$tmp/other" commit --quiet -m "docs: more" &&
  git -C "$tmp/other" push --quiet origin main && rm -rf "$tmp/other"
GH_TOKEN=x PATH=$tmp/bin:$PATH KARCHY_TITLEBARS_TRY=true daily "$newer" --push >/dev/null
check "rebased" "$(git -C "$tmp/origin.git" log --format=%s main | paste -sd'|' -)" \
  "feat(titlebars): window titlebars support Hyprland $series|docs: more|start"

# 8. Older than the range: nothing.
check "older" "$(daily 0.1.0 | tail -n 1)" "titlebars: Arch's Hyprland 0.1.0 is older than the range ($min); nothing to do"

echo "titlebars-ci: $pass passed, $failures failed"
((failures == 0))
