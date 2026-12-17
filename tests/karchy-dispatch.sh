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

# A command that lists its subcommands (karchy:subcommand=<arguments> —
# <summary>) has a help row for each, with that subcommand's own summary, in
# its own help, its group's and karchy commands; the rows are its arguments.
check() { if [[ $2 == "$3" ]]; then pass=$((pass + 1)); else failures=$((failures + 1)); printf 'FAIL: %s:\n--- got\n%s\n--- want\n%s\n' "$1" "$2" "$3"; fi; }
cat >"$tmp/karchy-rows" <<'ROWS'
#!/bin/bash

# karchy:summary=A command with subcommands
# karchy:subcommand=use <id> — Use a thing
# karchy:subcommand=reset — Reset the thing
# karchy:subcommand=show [--json] — Show the thing
echo "ran $*"
ROWS
printf '#!/bin/bash\n# karchy:summary=A command beside it\necho "ran $*"\n' >"$tmp/karchy-rows-beside"
chmod +x "$tmp/karchy-rows" "$tmp/karchy-rows-beside"
rows="  karchy rows use <id>       Use a thing
  karchy rows reset          Reset the thing
  karchy rows show [--json]  Show the thing"
check "subcommands: the command's own help" "$("$tmp/karchy" rows --help | sed -n '1,/^$/p')" "Usage:
$rows"
check "subcommands: no Arguments section repeats them" "$("$tmp/karchy" rows --help | grep -c '^Arguments:')" 0
# Which of the two commands comes first follows the session's language.
check "subcommands: the group's help" "$("$tmp/karchy" rows | grep 'karchy rows ' | grep -v beside | sed 's/  *$//')" "$rows"
check "subcommands: the group's help keeps the command beside it" "$("$tmp/karchy" rows | grep -c '^  karchy rows beside         A command beside it$')" 1
check "subcommands: karchy commands" "$("$tmp/karchy" commands | grep 'karchy rows ' | grep -v beside | sed 's/^  karchy rows \([a-z]*\).*  \([A-Z]\)/\1: \2/')" "use: Use a thing
reset: Reset the thing
show: Show the thing"
# shellcheck disable=SC2016 # the table's backticks
check "subcommands: the Markdown table" "$("$tmp/karchy" commands --markdown | grep -F '`karchy-rows`')" '| `karchy rows use <id>` | `karchy-rows` | Use a thing |
| `karchy rows reset` | `karchy-rows` | Reset the thing |
| `karchy rows show [--json]` | `karchy-rows` | Show the thing |'
check "subcommands: they are the command's arguments" "$("$tmp/karchy" commands --json | jq -r '.commands[] | select(.binary == "karchy-rows") | .args')" "use <id> | reset | show [--json]"
check "subcommands: one of them runs the command" "$("$tmp/karchy" rows reset)" "ran reset"
check "subcommands: bare, a command that needs one shows its rows" "$("$tmp/karchy" rows 2>&1 | grep -c -e 'ran' -e 'karchy rows reset')" 1
rm "$tmp/karchy-rows-beside"
"$tmp/karchy" rows >/dev/null 2>&1
check "subcommands: bare with no group, it fails with its help" "$?" 1
# An args line beside them stays the usage; a line that isn't "<arguments> —
# <summary>" is a mistake karchy commands --check names.
sed -i '3a # karchy:args=<use|reset|show> [more]' "$tmp/karchy-rows"
check "subcommands: an args line of its own is kept" "$("$tmp/karchy" commands --json | jq -r '.commands[] | select(.binary == "karchy-rows") | .args')" "<use|reset|show> [more]"
check "subcommands: and the rows still show" "$("$tmp/karchy" rows --help | grep -c 'karchy rows reset  *Reset the thing')" 1
sed -i 's/^# karchy:subcommand=reset — .*/# karchy:subcommand=reset: Reset the thing/' "$tmp/karchy-rows"
check "subcommands: a row without its summary fails the check" "$("$tmp/karchy" commands --check 2>&1 | grep -F 'karchy-rows')" "Invalid metadata in karchy-rows: subcommand must be '<arguments> — <summary>'"
rm "$tmp/karchy-rows"

# The real commands with rows: each action of karchy system has its own.
for f in "$root"/bin/karchy-system "$root"/bin/karchy-system-*; do ln -s "$f" "$tmp/${f##*/}"; done
check "karchy system: a row for each action" "$("$tmp/karchy" system --help | sed -n '2,8p' | awk '{ print $3 }' | paste -sd' ' -)" "logout reboot firmware-setup shutdown sleep suspend hibernate"
check "karchy system: hibernate says what it does" "$("$tmp/karchy" system | grep 'karchy system hibernate' | sed 's/  */ /g')" " karchy system hibernate Hibernate to disk"

echo "karchy-dispatch: $pass passed, $failures failed"
((failures == 0))
