#!/bin/bash
# tools/release-notes on a made-up history of releases and an old release
# candidate's tag: which release the notes start from, New and Fixed from
# feat and fix subjects, area names, overrides, unfinished wording kept off
# the page, and the Full Changelog link.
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

change "Area: an old subject" >/dev/null
change "feat(quick-install): every installed app shows Installed" >/dev/null
git tag -a v0.1.0 -m first
change "fix(updates): the hold names the library" >/dev/null
change "docs: how releases work" >/dev/null
change "feat(vpn): split tunnelling is planned" >/dev/null
# The release candidates' old tags stay in the history; they are no releases.
git tag -a v0.1.1-rc.1 -m rc1
change "feat(titlebars): window titlebars support Hyprland 0.58" >/dev/null
change "feat(settings): text size is a slider" >/dev/null
change "fix(ui): a slider takes Page Up" >/dev/null
git tag -a v0.1.1 -m patch

out=$("$tool" --repo o/k v0.1.1 2>"$tmp/err")
check "notes start at the release before, past an rc tag" "$out" "## New

- Settings: text size is a slider
- Titlebars: window titlebars support Hyprland 0.58

## Fixed

- UI: a slider takes Page Up
- Updates: the hold names the library

**Full Changelog**: https://github.com/o/k/compare/v0.1.0...v0.1.1"
check "unfinished wording is named, not shipped" "$(cat "$tmp/err")" \
  'release-notes: left out, it says "planned" (fix it in .github/release-notes-overrides): VPN: split tunnelling is planned'

out=$("$tool" v0.1.0 2>/dev/null)
check "the first release covers the whole history" "$out" "## New

- Quick install: every installed app shows Installed"
"$tool" v0.1.1-rc.1 >/dev/null 2>&1
check "an rc tag is no release" "$?" 2

# A patch, then a minor release.
change "fix(network): a trusted network is used at once" >/dev/null
git tag -a v0.1.2 -m patch
change "feat(files): Files opens archives" >/dev/null
change "fix(power): the dimmed level stays" >/dev/null
git tag -a v0.2.0 -m minor

out=$("$tool" v0.1.2 2>/dev/null)
check "a patch lists its fix" "$out" "## Fixed

- Network: a trusted network is used at once"
out=$("$tool" v0.2.0 2>/dev/null)
check "the next release starts at the patch" "$out" "## New

- Files: Files opens archives

## Fixed

- Power: the dimmed level stays"

mkdir -p .github
{
  echo "# fixed subjects"
  echo "$(git rev-parse v0.1.1~3 | cut -c1-10) feat(vpn): split tunnelling for chosen apps"
  echo "$(git rev-parse v0.1.1) -"
} >.github/release-notes-overrides
out=$("$tool" v0.1.1 2>"$tmp/err")
check "overrides replace and drop" "$out" "## New

- Settings: text size is a slider
- Titlebars: window titlebars support Hyprland 0.58
- VPN: split tunnelling for chosen apps

## Fixed

- Updates: the hold names the library"
check "nothing left out" "$(cat "$tmp/err")" ""

change "docs: a guide" >/dev/null
out=$("$tool" --previous v0.2.0 HEAD 2>/dev/null)
check "no feat or fix" "$out" "No new features or fixes since v0.2.0; this release carries maintenance changes."
"$tool" HEAD >/dev/null 2>&1
check "a commit needs --previous" "$?" 2

change "fix(vms): a VM starts" >/dev/null
change "fix(cli): a command ends" >/dev/null
out=$("$tool" --previous v0.2.0 HEAD 2>/dev/null)
check "VMs and CLI are spelled as people write them" "$out" "## Fixed

- CLI: a command ends
- VMs: a VM starts"

change "fix(update): an update finishes" >/dev/null
change "fix(update-check): a check ends" >/dev/null
out=$("$tool" --previous v0.2.0 HEAD 2>/dev/null)
check "karchy update's changes are listed under Updates" "$out" "## Fixed

- CLI: a command ends
- Update check: a check ends
- Updates: an update finishes
- VMs: a VM starts"

change "feat(alt-tab): the walk has every window" >/dev/null
out=$("$tool" --previous v0.2.0 HEAD 2>/dev/null | sed -n '/^## New/,/^$/p;/^- Alt/p' | sort -u)
check "Alt+Tab is written as its keys" "$(grep '^- Alt' <<<"$out")" "- Alt+Tab: the walk has every window"

echo "release-notes: $pass passed, $failures failed"
((failures == 0))
