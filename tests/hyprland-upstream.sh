#!/bin/bash
# packaging/ci/hyprland upstream (D-226) without the network or a build: in
# a made-up checkout with a local "origin", a stand-in release tarball, a
# stand-in build and a stand-in gh. A release that builds moves the pin in
# one commit (pkgver, checksum, the titlebars' .karchy<n>), pushed to main
# with checks started, also when main moved meanwhile; one that doesn't
# build opens the "needs a change" issue and moves nothing.
# Usage: tests/hyprland-upstream.sh [repo root]
set -uo pipefail
root=$(realpath "${1:-.}")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
pass=0 failures=0
check() { if [[ $2 == "$3" ]]; then pass=$((pass + 1)); else failures=$((failures + 1)); echo "FAIL: $1: got [$2] want [$3]"; fi; }

export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@localhost GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@localhost
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
unset GITHUB_ACTIONS GITHUB_RUN_ID GH_REPO
echo "a release" >"$tmp/source.tar.gz"
sum=$(sha256sum "$tmp/source.tar.gz" | cut -d' ' -f1)
export KARCHY_HYPRLAND_TARBALL=file://$tmp/source.tar.gz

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

# fresh: a made-up checkout with karchy's script and the two PKGBUILDs, and
# a bare origin it was pushed to.
fresh() {
  rm -rf "$tmp/origin.git" "$tmp/co" && : >"$GH_CALLS"
  git init --quiet --bare --initial-branch=main "$tmp/origin.git"
  mkdir -p "$tmp/co"
  (cd "$root" && cp --parents packaging/ci/hyprland packaging/pkgbuilds/hyprland/PKGBUILD \
    packaging/pkgbuilds/karchy-hyprland-titlebars/PKGBUILD "$tmp/co/")
  echo out/ >"$tmp/co/.gitignore"
  git -C "$tmp/co" init --quiet --initial-branch=main
  git -C "$tmp/co" add -A && git -C "$tmp/co" commit --quiet -m start
  git -C "$tmp/co" remote add origin "$tmp/origin.git"
  git -C "$tmp/co" push --quiet origin main
}
upstream() { (cd "$tmp/co" && packaging/ci/hyprland upstream --version 9.9.9 "$@" 2>&1); }
pin() { sed -n 's/^pkgver=//p' "$1/packaging/pkgbuilds/hyprland/PKGBUILD"; }
karchy_n() { sed -n 's/^# karchy:version-cmd=.*\.karchy\([0-9]*\)_h.*/\1/p' "$1/packaging/pkgbuilds/karchy-hyprland-titlebars/PKGBUILD"; }

fresh
pin0=$(pin "$tmp/co")
n0=$(karchy_n "$tmp/co")

# 1. Builds, --commit: one commit with the pin move, nothing else, no issue.
out=$(KARCHY_UPSTREAM_BUILD=true upstream --commit)
check "commit subject" "$(git -C "$tmp/co" log -1 --format=%s)" "feat(hyprland): Hyprland 9.9.9"
check "commit files" "$(git -C "$tmp/co" show --name-only --format= HEAD | paste -sd' ' -)" \
  "packaging/pkgbuilds/hyprland/PKGBUILD packaging/pkgbuilds/karchy-hyprland-titlebars/PKGBUILD"
check "pin" "$(pin "$tmp/co")" "9.9.9"
check "checksum" "$(sed -n "s/^sha256sums=('\(.*\)')/\1/p" "$tmp/co/packaging/pkgbuilds/hyprland/PKGBUILD")" "$sum"
check "karchy<n>" "$(karchy_n "$tmp/co")" "$((n0 + 1))"
check "only the pin lines" "$(git -C "$tmp/co" show --format= HEAD | grep -c '^[-+][^-+]')" "6"
check "no issue" "$(grep -c '== issue' <<<"$out")" "0"
check "says so" "$(grep -o 'ready, pin moved in [0-9a-f]*' <<<"$out" | cut -d' ' -f1-4)" "ready, pin moved in"
check "nothing pushed" "$(git -C "$tmp/origin.git" log -1 --format=%s main)" "start"
# ... and the next run finds nothing new.
check "then nothing new" "$(upstream --commit | tail -n 1)" "upstream: Hyprland 9.9.9, pinned 9.9.9: nothing new"

# 2. Builds, no --commit: the "ready" issue with the change, no commit.
fresh
out=$(KARCHY_UPSTREAM_BUILD=true upstream)
check "no commit" "$(git -C "$tmp/co" log -1 --format=%s)" "start"
check "ready issue" "$(grep -o '== issue (open): Hyprland 9.9.9 is ready for karchy' <<<"$out")" "== issue (open): Hyprland 9.9.9 is ready for karchy"
check "issue's diff" "$(grep -c "^+pkgver=9.9.9\|^-pkgver=$pin0\|karchy$((n0 + 1))_h" <<<"$out")" "3"

# 3. Doesn't build: "needs a change", nothing moves, even with --push.
fresh
out=$(KARCHY_UPSTREAM_BUILD='echo "error: no member named foo"; false' upstream --push)
check "broken: no commit" "$(git -C "$tmp/co" log -1 --format=%s)" "start"
check "broken: issue" "$(grep -o "== issue (open): Hyprland 9.9.9 needs a change for karchy's titlebars" <<<"$out")" \
  "== issue (open): Hyprland 9.9.9 needs a change for karchy's titlebars"
check "broken: log in it" "$(grep -c 'no member named foo' <<<"$out")" "1"
check "broken: pin" "$(pin "$tmp/co")" "$pin0"

# 4. --push: on origin's main, and checks started there.
fresh
out=$(GH_TOKEN=x PATH=$tmp/bin:$PATH KARCHY_UPSTREAM_BUILD=true upstream --push)
check "pushed" "$(git -C "$tmp/origin.git" log -1 --format=%s main)" "feat(hyprland): Hyprland 9.9.9"
check "checks started" "$(grep -c '^gh workflow run checks.yml --ref main$' "$GH_CALLS")" "1"

# 5. main moved meanwhile: rebased onto it and pushed.
fresh
git clone --quiet "$tmp/origin.git" "$tmp/other" && echo more >"$tmp/other/README" &&
  git -C "$tmp/other" add README && git -C "$tmp/other" commit --quiet -m "docs: more" &&
  git -C "$tmp/other" push --quiet origin main && rm -rf "$tmp/other"
out=$(GH_TOKEN=x PATH=$tmp/bin:$PATH KARCHY_UPSTREAM_BUILD=true upstream --push)
check "rebased" "$(git -C "$tmp/origin.git" log --format=%s main | paste -sd'|' -)" "feat(hyprland): Hyprland 9.9.9|docs: more|start"

# 6. main moved the pin itself meanwhile: no push, the "ready" issue says why.
fresh
git clone --quiet "$tmp/origin.git" "$tmp/other" &&
  sed -i 's/^pkgver=.*/pkgver=9.9.8/' "$tmp/other/packaging/pkgbuilds/hyprland/PKGBUILD" &&
  git -C "$tmp/other" commit --quiet -am "feat(hyprland): Hyprland 9.9.8" &&
  git -C "$tmp/other" push --quiet origin main && rm -rf "$tmp/other"
out=$(GH_TOKEN=x PATH=$tmp/bin:$PATH KARCHY_UPSTREAM_BUILD=true upstream --push)
check "conflict: origin" "$(git -C "$tmp/origin.git" log -1 --format=%s main)" "feat(hyprland): Hyprland 9.9.8"
check "conflict: issue" "$(grep -c "gh issue create --title Hyprland 9.9.9 is ready for karchy" "$GH_CALLS")" "1"
check "conflict: no checks" "$(grep -c 'workflow run' "$GH_CALLS")" "0"
check "conflict: says why" "$(grep -o "the pin move doesn't apply on main any more" <<<"$out" | head -n 1)" "the pin move doesn't apply on main any more"

echo "hyprland-upstream: $pass passed, $failures failed"
((failures == 0))
