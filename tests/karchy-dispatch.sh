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

# ---------------------------------------------------------- tab completion
# karchy commands --complete <word>... <current> prints what can follow the
# words typed, one a line, with what it is after a tab. A made-up set of
# commands first: a group with a command of its own, a hidden one, one moved
# in from another file name, an alias, options, and names from a lister.
c=$tmp/complete
mkdir -p "$c"
cp "$root/bin/karchy" "$c/karchy"
for f in "$root"/bin/karchy-i18n*; do ln -s "$f" "$c/${f##*/}"; done
command_file() {
  { printf '#!/bin/bash\n'; printf '# karchy:%s\n' "${@:2}"; printf 'echo "ran $*"\n'; } >"$c/karchy-$1"
  chmod +x "$c/karchy-$1"
}
command_file pet 'summary=Look after the pet' 'args=[status | feed <dry|wet> [--quiet] | name <name>]'
command_file pet-walk 'summary=Walk the pet' 'args=[--far] [--lead <length>] <park|street> [minutes]' 'aliases=karchy walk'
command_file pet-secret 'summary=Not for people' 'hidden=true'
command_file moved 'summary=Groom the pet' 'group=pet' 'name=groom' 'args=brush | wash SOAP'
command_file paint-set 'summary=Set the colour' 'args=[--dry] <colour-name> | reset' 'complete=karchy-paint-list'
command_file tool 'summary=Use a tool' 'subcommand=cut <length> — Cut to a length' 'subcommand=glue [fast|slow] — Glue it' 'subcommand=-l|--list — List the tools'
printf '#!/bin/bash\n# karchy:summary=List the colours\nprintf "%%s\\n" "Deep Blue" Red\n' >"$c/karchy-paint-list"
chmod +x "$c/karchy-paint-list"
offered() { "$c/karchy" commands --complete "$@" | cut -f1 | paste -sd'|' -; }
check "complete: the first word is every group and command, hidden ones left out" "$(offered "" | tr '|' '\n' | sort | paste -sd' ' -)" "commands moved paint pet tool walk"
check "complete: a group's commands, then its own arguments" "$(offered pet "")" "groom|walk|status|feed|name"
check "complete: with what each does" "$("$c/karchy" commands --complete pet "" | grep -e groom -e walk)" "groom	Groom the pet
walk	Walk the pet"
check "complete: a command says what it does at the first word too" "$("$c/karchy" commands --complete "" | grep -e '^tool' -e '^walk' -e '^commands' | sort)" "commands	List every command
tool	Use a tool
walk	Walk the pet"
check "complete: a choice after a word" "$(offered pet feed "")" "dry|wet"
check "complete: an option where the usage has it" "$(offered pet feed dry -)" "--quiet"
check "complete: and not before" "$(offered pet feed -)" ""
check "complete: a placeholder offers nothing" "$(offered pet name "")" ""
check "complete: past optional options" "$(offered pet walk "")" "park|street"
check "complete: an option typed is passed over" "$(offered pet walk --far "")" "park|street"
check "complete: an option's value is the person's to type" "$(offered pet walk --lead "")" ""
check "complete: the words go on after an option's value" "$(offered pet walk --lead 3m "")" "park|street"
check "complete: options once the word starts with a dash" "$(offered pet walk - | tr '|' '\n' | sort | paste -sd'|' -)" "--far|--lead"
check "complete: an alias takes its command's arguments" "$(offered walk "")" "park|street"
check "complete: a moved command under its group" "$(offered pet groom "")" "brush|wash"
check "complete: and under its file's name" "$(offered moved "")" "brush|wash"
check "complete: a placeholder in capitals is not a word" "$(offered moved wash "")" ""
check "complete: names from the command that lists them, beside the usage's words" "$(offered paint set "")" "Deep Blue|Red|reset"
check "complete: names after an option" "$(offered paint set --dry "")" "Deep Blue|Red"
check "complete: names for the first argument only" "$(offered paint set Red "")" ""
check "complete: subcommand rows are the arguments, with what each does" "$("$c/karchy" commands --complete tool "")" "cut	Cut to a length
glue	Glue it"
check "complete: a row's options" "$(offered tool -)" "-l|--list"
check "complete: a row's choices" "$(offered tool glue "")" "fast|slow"
check "complete: karchy commands' own options" "$(offered commands "")" "--all|--json|--markdown|--check"
check "complete: a word no command starts with" "$(offered nosuch "")" ""
sed -i 's/^# karchy:complete=.*/# karchy:complete=paint-list/' "$c/karchy-paint-set"
check "complete: a lister that is no karchy command fails the check" "$("$c/karchy" commands --check 2>&1 | grep -F paint-set)" "Invalid metadata in karchy-paint-set: complete must name a karchy- command"

# The real commands. Every word of every visible command's route is offered
# after the words before it, so no command is out of Tab's reach.
export PATH=$root/bin:$PATH
unset WAYLAND_DISPLAY HYPRLAND_INSTANCE_SIGNATURE DISPLAY
real() { "$root/bin/karchy" commands --complete "$@" | cut -f1; }
json=$("$root/bin/karchy" commands --json)
check "complete: the real first words are the visible commands' first words" "$(real "" | sort)" \
  "$({ jq -r '.commands[] | select(.hidden | not) | .routes[] | split(" ")[1]' <<<"$json"; echo commands; } | sort -u)"
missing=""
while IFS=$'\t' read -r before words; do
  read -ra prefix <<<"$before"
  got=$(real "${prefix[@]}" "")
  for word in $words; do
    grep -qxF -- "$word" <<<"$got" || missing+="karchy $before $word"$'\n'
  done
done < <(jq -r '[.commands[] | select(.hidden | not) | (.route, (.aliases[])) | split(" ")[1:] | select(length > 1)
  | range(1; length) as $i | {before: (.[:$i] | join(" ")), word: .[$i]}]
  | group_by(.before)[] | [.[0].before, (map(.word) | unique | join(" "))] | @tsv' <<<"$json")
check "complete: every visible command is reached word by word" "$missing" ""
check "complete: no advertised group is empty" "$(comm -23 <("$root/bin/karchy" --help | sed -n '/^Groups:/,/^$/p' | awk 'NR > 1 && NF { print $1 }' | sort) \
  <(jq -r '.commands[] | select(.hidden | not) | .binary | sub("^karchy-"; "") | (., split("-")[0])' <<<"$json" | sort -u))" ""
got=$(real system "")
check "complete: karchy system has its actions and its commands" "$(for word in lock hibernate suspend sleep reboot; do grep -qx "$word" <<<"$got" || echo "$word"; done)" ""
check "complete: an action under its own name takes nothing more" "$(real reboot "")" ""
check "complete: karchy settings offers the sections" "$(real settings "" | grep -c -x -e storage -e displays -e search)" 3
check "complete: a section's own command is not what follows it" "$(real settings storage "")" ""
check "complete: theme names" "$(real theme set "" | grep -c -x -e 'Tokyo Night' -e 'Catppuccin Latte')" 2
check "complete: icon names" "$(real icon "" | grep -c -x -e system.lock -e brand.karchy)" 2
check "complete: font names come from karchy font list" "$(sed -n 's/^# karchy:complete=//p' "$root/bin/karchy-font-set" "$root/bin/karchy-font-app-set" | paste -sd' ' -)" "karchy-font-list karchy-font-app-list"

# fish, where it is installed: the file karchy ships asks the command above.
if command -v fish >/dev/null; then
  mkdir -p "$tmp/folder2"
  touch "$tmp/folder2/picture.png"
  in_fish() { (cd "$tmp/folder2" && HOME=$tmp/home XDG_CONFIG_HOME=$tmp/home/.config XDG_DATA_HOME=$tmp/home/.local/share fish --no-config -c "source $root/system/fish/completions/karchy.fish; complete -C '$1'" 2>&1); }
  check "fish: a theme's name, spaces and all" "$(in_fish 'karchy theme set To')" "Tokyo Night"
  check "fish: a name after an opening quote" "$(in_fish 'karchy theme set "Catppuccin L')" "Catppuccin Latte"
  check "fish: a command with what it does" "$(in_fish 'karchy system hib')" "hibernate	Hibernate to disk"
  check "fish: a file where the word is free text" "$(in_fish 'karchy theme bg set ')" "picture.png"
else
  echo "skip: no fish here for the completion file"
fi

echo "karchy-dispatch: $pass passed, $failures failed"
((failures == 0))
