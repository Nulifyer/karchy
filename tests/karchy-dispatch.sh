#!/bin/bash
# Which commands the karchy dispatcher runs bare and which print their usage,
# read from each command's karchy:args line: a command runs with no
# arguments when one of its forms (split on " | " outside brackets) is all
# optional. Fake commands stand in for the real ones.
# Usage: tests/karchy-dispatch.sh [repo root]
set -uo pipefail
root=$(realpath "${1:-.}")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
pass=0 failures=0
cp "$root/bin/karchy" "$tmp/karchy"
for f in "$root"/bin/karchy-i18n*; do ln -s "$f" "$tmp/${f##*/}"; done
export KARCHY_PATH=$root HOME=$tmp/home

fake() {
  printf '#!/bin/bash\n# karchy:summary=A test command\n# karchy:args=%s\necho "ran $*"\n' "$2" >"$tmp/karchy-$1"
  chmod +x "$tmp/karchy-$1"
}
bare() {
  local name=$1 args=$2 want=$3 got
  fake "$name" "$args"
  got=$("$tmp/karchy" "$name" 2>/dev/null | head -1)
  [[ $got == "ran " ]] && got=runs || got=usage
  if [[ $got == "$want" ]]; then pass=$((pass + 1)); else failures=$((failures + 1)); echo "FAIL: karchy $name with args [$args]: got $got, want $want"; fi
}

bare plain '' runs
bare flags '[-y | --plan | --confirmed <checked> | --status]' runs
bare words '[status | available | set <stable|nightly>]' runs
bare nested '[status [--json] | mode [off|auto|on] | on | off]' runs
bare first-optional '[search] | window [search] | info <id>' runs
bare grouped '[[--ask] [up|down|SCALE] | --keep | --go-back]' runs
bare needed '<name>' usage
bare all-needed 'on | off | status [--json]' usage
bare inner-optional 'run [--machine | --user] | status [--machine | --user]' usage

# The real update command, as people type it.
fake update "$(sed -n 's/^# karchy:args=//p' "$root/bin/karchy-update")"
got=$("$tmp/karchy" update 2>/dev/null | head -1)
if [[ $got == "ran " ]]; then pass=$((pass + 1)); else failures=$((failures + 1)); echo "FAIL: karchy update printed [$got], not the update"; fi

# What a command's args line says doesn't depend on the files of the folder
# karchy is run in: "[-y]" is a flag, also beside a file named y. A command
# of flags only takes no word, so `karchy gate sub` lists the sub commands.
fake gate '[-y]'
fake gate-sub-one ''
mkdir -p "$tmp/folder"
touch "$tmp/folder/y" "$tmp/folder/-"
got=$(cd "$tmp/folder" && "$tmp/karchy" gate sub 2>/dev/null | grep -c 'karchy gate sub one')
if [[ $got == 1 ]]; then pass=$((pass + 1)); else failures=$((failures + 1)); echo "FAIL: karchy gate sub beside a file named y ran the command instead of listing its sub commands"; fi

echo "karchy-dispatch: $pass passed, $failures failed"
((failures == 0))
