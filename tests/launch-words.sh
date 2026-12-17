#!/bin/bash
# The launch commands hand a command's words to the program as they are: a web
# address or a file name is full of characters a shell acts on (&, ;, $), and
# none of them runs. One string, a keybinding's own command line, is still
# read by the shell. A private window's flag replaces the --private argument
# only, never the same text inside an address. A TUI's terminal window is
# named after the program it runs. The scripts run for real against stand-ins
# for Hyprland, setsid and the browser.
# Usage: tests/launch-words.sh [checkout]   (default: this checkout)
root=${1:-$(cd "$(dirname "$0")/.." && pwd)}
fails=0
ok() { echo "ok   $1"; }
bad() { echo "FAIL $1"; fails=1; }
check() {
  local name=$1 want=$2 got=$3
  if [[ $got == "$want" ]]; then ok "$name"; else bad "$name: got [$got], want [$want]"; fi
}

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work"/{bin,state,data/applications}
export KARCHY_PATH=$root STATE=$work/state XDG_DATA_HOME=$work/data XDG_DATA_DIRS=$work/none
export PATH="$work/bin:$root/bin:/usr/bin:/bin" LANG=C.UTF-8 LC_ALL=C.UTF-8 LANGUAGE=en
unset WAYLAND_DISPLAY HYPRLAND_INSTANCE_SIGNATURE

stub() { cat >"$work/bin/$1" && chmod 755 "$work/bin/$1"; }

# Hyprland's window list is $STATE/clients; a focus request is kept.
stub hyprctl <<'STUB'
#!/bin/bash
if [[ $1 == clients ]]; then cat "$STATE/clients"; else echo "hyprctl $*" >>"$STATE/log"; fi
STUB
# What would have been started, one word a line. The launch scripts that end
# in setsid are followed through by running the karchy command they name.
stub setsid <<'STUB'
#!/bin/bash
if [[ $1 == karchy-launch-* ]]; then exec "$@"; fi
printf '%s\n' "$@" >"$STATE/started"
STUB
stub karchy-cmd-default-browser <<'STUB'
#!/bin/bash
echo test-browser.desktop
STUB
stub karchy-cmd-browser-handoff <<'STUB'
#!/bin/bash
printf '%s\n' "$@" >"$STATE/started"
STUB
stub karchy-notification-send <<'STUB'
#!/bin/bash
exit 0
STUB
# A Chromium-family browser: its --help says nothing of Firefox's.
stub test-browser <<'STUB'
#!/bin/bash
exit 0
STUB
printf '[Desktop Entry]\nType=Application\nName=Test\nExec=test-browser %%U\n' >"$work/data/applications/test-browser.desktop"
cp "$work/data/applications/test-browser.desktop" "$work/data/applications/chromium.desktop"

fresh() {
  echo '[]' >"$STATE/clients"
  : >"$STATE/log"
  rm -f "$STATE/started" "$STATE/ran" "$STATE/ran2"
}
started() { paste -sd'|' "$STATE/started" 2>/dev/null; }
ran() { [[ -e $STATE/ran || -e $STATE/ran2 ]] && echo yes || echo no; }

# An address that would run two commands if a shell read it.
# shellcheck disable=SC2016 # the $(...) is the text under test, not for this shell
address='https://example.com/?a=1&b=$(touch $STATE/ran);touch $STATE/ran2'

# --- karchy-launch-or-focus-webapp ---
fresh
karchy-launch-or-focus-webapp Example "$address" --flag >/dev/null 2>&1
check "a web app's address reaches the browser as one word" "test-browser|--app=$address|--flag" "$(started)"
check "a web app's address runs nothing" no "$(ran)"

# --- karchy-launch-or-focus ---
fresh
karchy-launch-or-focus Notes -- editor "$address" "two words" >/dev/null 2>&1
check "words after -- start as they are" "editor|$address|two words" "$(started)"
check "words after -- run nothing" no "$(ran)"

fresh
karchy-launch-or-focus Signal "signal-desktop --name 'two words'" >/dev/null 2>&1
check "one string is read as a command line" "signal-desktop|--name|two words" "$(started)"

fresh
karchy-launch-or-focus Signal >/dev/null 2>&1
check "no command starts the app by its name" "uwsm-app|--|Signal" "$(started)"

fresh
karchy-launch-or-focus Signal -- >/dev/null 2>&1; status=$?
check "-- with no command is refused" 1 "$status"
check "-- with no command starts nothing" "" "$(started)"

fresh
karchy-launch-or-focus >/dev/null 2>&1; status=$?
check "no arguments is refused" 1 "$status"

fresh
echo '[{"class":"org.example.Notes","title":"Notes","address":"0xabc"}]' >"$STATE/clients"
karchy-launch-or-focus Notes -- editor >/dev/null 2>&1
check "an open window is focused" 1 "$(grep -c 'address:0xabc' "$STATE/log")"
check "an open window starts nothing" "" "$(started)"

# --- karchy-launch-or-focus-tui, karchy-launch-tui ---
# A TUI starts through one line of sh that names the window after the program
# (OSC 2) and then becomes the program, with its words as they are.
# shellcheck disable=SC2016 # the line is sh's to read, in the terminal
named='sh|-c|printf "\033]2;%s\007" "$1"; shift; exec "$@"|_'
# What the terminal would run, run here: the title it is sent, then the words
# the program gets, one in each pair of brackets.
stub shown <<'STUB'
#!/bin/bash
(($# == 0)) || printf '[%s]' "$@"
STUB
in_terminal() {
  local words=()
  mapfile -t words <"$STATE/started"
  while ((${#words[@]} > 0)) && [[ ${words[0]} != "-e" ]]; do words=("${words[@]:1}"); done
  "${words[@]:1}" | sed 's/\x1b\]2;\([^\x07]*\)\x07/<title \1>/'
}

# shellcheck disable=SC2016 # as above
file='$(touch $STATE/ran).txt'
fresh
karchy-launch-or-focus-tui nvim "$file" >/dev/null 2>&1
check "a TUI's arguments reach it as they are" "uwsm-app|-p|OOMPolicy=continue|--|xdg-terminal-exec|--app-id=org.karchy.nvim|-e|$named|nvim|nvim|$file" "$(started)"
check "a TUI's arguments run nothing" no "$(ran)"

fresh
karchy-launch-or-focus-tui --app-id=org.example.files yazi "two words" >/dev/null 2>&1
check "a TUI's own app id is kept" "uwsm-app|-p|OOMPolicy=continue|--|xdg-terminal-exec|--app-id=org.example.files|-e|$named|yazi|yazi|two words" "$(started)"

fresh
karchy-launch-or-focus-tui "lazydocker --all" >/dev/null 2>&1
check "a TUI given as one string is read as a command line" "uwsm-app|-p|OOMPolicy=continue|--|xdg-terminal-exec|--app-id=org.karchy.lazydocker|-e|$named|lazydocker|lazydocker|--all" "$(started)"

fresh
karchy-launch-or-focus-tui >/dev/null 2>&1; status=$?
check "a TUI with no command is refused" 1 "$status"

fresh
karchy-launch-tui -n one >/dev/null 2>&1
check "a command that looks like an option still names its window" "uwsm-app|-p|OOMPolicy=continue|--|xdg-terminal-exec|--app-id=org.karchy.-n|-e|$named|-n|-n|one" "$(started)"

fresh
karchy-launch-tui shown "two words" "$file" >/dev/null 2>&1
check "a TUI's window is named after the program, which gets its words" "<title shown>[two words][$file]" "$(in_terminal)"
check "naming the window runs nothing" no "$(ran)"

fresh
karchy-launch-tui "$work/bin/shown" --all >/dev/null 2>&1
check "a program given by its path names the window without the folders" "<title shown>[--all]" "$(in_terminal)"

fresh
karchy-launch-tui env -u UNSET_ME PINNED=yes shown --all >/dev/null 2>&1
check "behind env, the window is named after the program env runs" "<title shown>[--all]" "$(in_terminal)"

fresh
karchy-launch-tui --app-id=org.example.files shown >/dev/null 2>&1
check "a window with an app id of its own is named after the program too" "<title shown>" "$(in_terminal)"

# --- karchy-launch-browser ---
fresh
karchy-launch-browser --private "https://example.com/--private-notes" >/dev/null 2>&1
check "the private flag replaces the --private argument only" "test-browser|--incognito|https://example.com/--private-notes" "$(started)"

fresh
karchy-launch-browser "https://example.com/?q=a --private b" >/dev/null 2>&1
check "--private inside an address opens no private window" "test-browser|https://example.com/?q=a --private b" "$(started)"

(( fails == 0 )) && echo "launch-words: all as expected"
exit "$fails"
