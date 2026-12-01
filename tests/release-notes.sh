#!/bin/bash
# tools/release-notes on a made-up history with rc, stable and fast-fix tags:
# which release the notes start from, New and Fixed from feat and fix
# subjects, area names, a moved Hyprland pin as one line, a fast fix the
# previous release already carries left out, overrides, unfinished wording
# kept off the page, and the Full Changelog link.
# Usage: tests/release-notes.sh [repo root]
set -uo pipefail
root=$(realpath "${1:-.}")
tool=$root/tools/release-notes
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
pass=0 failures=0
check() { if [[ $2 == "$3" ]]; then pass=$((pass + 1)); else failures=$((failures + 1)); printf 'FAIL: %s:\n--- got\n%s\n--- want\n%s\n' "$1" "$2" "$3"; fi; }

cd "$tmp" || exit 1
git init -q -b main . && git config user.name t && git config user.email t@t
change() { echo "$RANDOM $1" >>"${2:-file}"; git add -A; git commit -q -m "$1"; git rev-parse HEAD; }
pkgbuild=packaging/pkgbuilds/hyprland/PKGBUILD
mkdir -p "${pkgbuild%/*}" && echo "pkgver=0.57.2" >"$pkgbuild"

change "Area: an old subject" >/dev/null
change "feat(quick-install): every installed app shows Installed" >/dev/null
git tag -a v0.1.0-rc.1 -m rc1
change "fix(updates): the hold names the library" >/dev/null
change "docs: how releases work" >/dev/null
change "feat(vpn): split tunnelling is planned" >/dev/null
sed -i 's/0.57.2/0.58.0/' "$pkgbuild"
change "feat(hyprland): Hyprland 0.58.0" >/dev/null
change "feat(settings): text size is a slider" >/dev/null
change "fix(ui): a slider takes Page Up" >/dev/null
git tag -a v0.1.0-rc.2 -m rc2

out=$("$tool" --repo o/k v0.1.0-rc.2 2>"$tmp/err")
check "rc notes start at the rc before" "$out" "## New

- Hyprland 0.58.0
- Settings: text size is a slider

## Fixed

- UI: a slider takes Page Up
- Updates: the hold names the library

**Full Changelog**: https://github.com/o/k/compare/v0.1.0-rc.1...v0.1.0-rc.2"
check "unfinished wording is named, not shipped" "$(cat "$tmp/err")" \
  'release-notes: left out, it says "planned" (fix it in .github/release-notes-overrides): VPN: split tunnelling is planned'

out=$("$tool" v0.1.0-rc.1 2>/dev/null)
check "the first release covers the whole history" "$out" "## New

- Hyprland 0.57.2
- Quick install: every installed app shows Installed"

# The first stable, then a fast fix on top of it, while main goes on.
git tag -a v0.1.0 -m stable "v0.1.0-rc.2^{}"
fix=$(change "fix(network): a trusted network is used at once")
change "feat(files): Files opens archives" >/dev/null
git checkout -q -b fast v0.1.0
git cherry-pick -x "$fix" >/dev/null
git tag -a v0.1.1 -m fast
git checkout -q main
change "fix(power): the dimmed level stays" >/dev/null
git tag -a v0.2.0-rc.1 -m rc

out=$("$tool" v0.1.0 2>/dev/null)
check "stable notes start at the stable before (none: everything, the pin once)" "$(grep -c '^- ' <<<"$out"):$(grep -c Hyprland <<<"$out")" 5:1
out=$("$tool" v0.1.1 2>/dev/null)
check "a stable patch lists its fix" "$out" "## Fixed

- Network: a trusted network is used at once"
out=$("$tool" v0.2.0-rc.1 2>/dev/null)
check "the next rc starts at the patch and leaves out the fix it carries" "$out" "## New

- Files: Files opens archives

## Fixed

- Power: the dimmed level stays"

mkdir -p .github
{
  echo "# fixed subjects"
  echo "$(git rev-parse v0.1.0-rc.2~3 | cut -c1-10) feat(vpn): split tunnelling for chosen apps"
  echo "$(git rev-parse v0.1.0-rc.2) -"
} >.github/release-notes-overrides
out=$("$tool" v0.1.0-rc.2 2>"$tmp/err")
check "overrides replace and drop" "$out" "## New

- Hyprland 0.58.0
- Settings: text size is a slider
- VPN: split tunnelling for chosen apps

## Fixed

- Updates: the hold names the library"
check "nothing left out" "$(cat "$tmp/err")" ""

change "docs: a guide" >/dev/null
out=$("$tool" --previous v0.2.0-rc.1 HEAD 2>/dev/null)
check "no feat or fix" "$out" "No new features or fixes since v0.2.0-rc.1; this release carries maintenance changes."
"$tool" HEAD >/dev/null 2>&1
check "a commit needs --previous" "$?" 2

echo "release-notes: $pass passed, $failures failed"
((failures == 0))
