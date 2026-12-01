#!/bin/bash
# tools/commit-subjects on a made-up history: the subject form, the
# unfinished-wording phrases, overrides that fix or drop a subject, and the
# --wording filter tools/release-notes uses.
# Usage: tests/commit-subjects.sh [repo root]
set -uo pipefail
root=$(realpath "${1:-.}")
tool=$root/tools/commit-subjects
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
pass=0 failures=0
check() { if [[ $2 == "$3" ]]; then pass=$((pass + 1)); else failures=$((failures + 1)); echo "FAIL: $1: got [$2] want [$3]"; fi; }

cd "$tmp" || exit 1
git init -q -b main . && git config user.name t && git config user.email t@t
commit() { git commit -q --allow-empty -m "$1"; git rev-parse HEAD; }
base=$(commit "Area: an old subject from before the rule")

good=$(commit "feat(quick-install): every installed app shows Installed")
commit "docs: the release flow" >/dev/null
commit "ci(hyprland): rebuild hourly" >/dev/null
commit 'Revert "feat(x): something"' >/dev/null
out=$("$tool" "$base..HEAD"); status=$?
check "good subjects pass" "$status:$out" "0:"

bad_form=$(commit "Settings: a subject in the old form")
bad_word=$(commit "fix(updates): the hold works for now")
commit "feat(vpn): split tunnelling is planned" >/dev/null
out=$("$tool" "$good..HEAD"); status=$?
check "bad subjects fail" "$status" 1
check "old form named" "$(grep -c "^${bad_form:0:9} Settings: a subject" <<<"$out")" 1
check "phrase named" "$(grep -c 'says "for now"' <<<"$out")" 1
check "planned named" "$(grep -c 'says "planned"' <<<"$out")" 1
check "how to fix" "$(grep -c 'release-notes-overrides' <<<"$out")" 1
check "words inside words pass" "$(printf 'fix(x): wipe the disk\nfix(y): a plannedness\n' | "$tool" --wording; echo $?)" 0
check "the phrases in any case" "$(printf 'feat(x): Not Yet there\n' | "$tool" --wording | cut -f1)" "not yet"

mkdir -p .github
{
  echo "# fixes"
  echo "${bad_form:0:10} fix(settings): a subject in the new form"
  echo "$bad_word -"
} >.github/release-notes-overrides
out=$("$tool" "$good..HEAD"); status=$?
check "overrides fix two, the third still fails" "$status:$(grep -c '^[0-9a-f]\{9\} ' <<<"$out")" "1:1"
echo "$(git rev-parse HEAD) feat(vpn): split tunnelling for chosen apps" >>.github/release-notes-overrides
out=$("$tool" "$good..HEAD"); status=$?
check "all fixed by overrides" "$status:$out" "0:"
echo "$good feat: not yet" >other-overrides
out=$("$tool" --overrides other-overrides "$base..$good"); status=$?
check "--overrides names another file" "$status" 1

echo "commit-subjects: $pass passed, $failures failed"
((failures == 0))
