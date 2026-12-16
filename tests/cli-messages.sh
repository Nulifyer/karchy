#!/bin/bash
# What karchy's commands say when they refuse something, before they change
# anything, in English from en/cli.json (karchy-i18n). Each case stops at
# its first check: nothing here writes outside a temporary folder or talks
# to the running shell.
# Usage: tests/cli-messages.sh [repo root]
set -uo pipefail
root=$(realpath "${1:-.}")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
pass=0 failures=0
check() { if [[ $2 == "$3" ]]; then pass=$((pass + 1)); else failures=$((failures + 1)); echo "FAIL: $1: got [$2] want [$3]"; fi; }
mkdir -p "$tmp/bin" "$tmp/home"
# The running shell is left alone.
printf '#!/bin/bash\nexit 1\n' >"$tmp/bin/karchy-shell"
chmod +x "$tmp/bin/karchy-shell"
export KARCHY_PATH=$root HOME=$tmp/home XDG_CONFIG_HOME=$tmp/home/.config XDG_STATE_HOME=$tmp/home/.local/state
export PATH=$tmp/bin:$root/bin:$PATH
said() { "$@" 2>&1; echo "exit $?"; }

# karchy bar
check "bar: a position it doesn't have" "$(said karchy-bar position middle)" "karchy-bar: position must be top, bottom, left, or right
exit 1"
check "bar: two sizes" "$(said karchy-bar size small large)" "karchy-bar: size takes a single value
exit 1"
check "bar: an option it doesn't have" "$(said karchy-bar put karchy.clock --nowhere)" "karchy-bar: unknown option: --nowhere
exit 1"

# karchy
check "karchy: a command it doesn't know" "$(said karchy frobnicate)" "Unknown karchy command: karchy frobnicate
Run 'karchy commands --all' to discover available commands.
exit 127"

# karchy plugin
check "plugin: enable at a section the bar doesn't have" "$(said karchy-plugin-enable karchy.clock --section nowhere)" "karchy-plugin-enable: section must be left, centerBegin, center, centerEnd, tray, or right
exit 1"
check "plugin: disable without an id" "$(said karchy-plugin-disable)" "karchy-plugin-disable: plugin id is required
exit 1"

# karchy settings, fonts, git addresses
check "settings: a section it doesn't have" "$(said karchy-settings nowhere | head -n 1)" 'karchy settings: there is no "nowhere" section.'
check "font: one that isn't installed" "$(said karchy-font-set "No Such Font Mono")" "'No Such Font Mono' is not an installed monospace font. karchy font list shows the ones that are.
exit 1"
check "theme color: --file without a file" "$(said timeout 5 karchy-theme-color --file)" "Usage: karchy-theme-color [--file <colors.toml>] (--all | --raw | <key> [fallback])
exit 1"
check "git address: a transport helper" "$(said karchy-git-url-check "ext::sh")" "karchy-git-url-check: 'ext::sh' names a git option or transport helper, not a repository.
exit 1"
check "gum: the keys under a choice" "$(karchy-i18n gum.chooseKeys)" "↑↓ move · enter select · esc cancel"
check "packages: behind" "$(karchy-i18n --count 1 pkg.behind 1)" "This system is behind: 1 package has an update waiting, and new packages
can't be added until it is installed."

echo "cli-messages: $pass passed, $failures failed"
((failures == 0))
