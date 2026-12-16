#!/bin/bash
# A config file of the person's that is a link (a dotfiles folder) stays a
# link when a karchy command changes it: the change lands in the file it
# points at. karchy-display-text-size with ~/.config/karchy/shell.toml, in a
# made-up home with stand-ins for GTK's settings, the terminals and the shell.
# Usage: tests/linked-configs.sh [repo root]
set -uo pipefail
root=$(realpath "${1:-.}")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
pass=0 failures=0
check() { if [[ $2 == "$3" ]]; then pass=$((pass + 1)); else failures=$((failures + 1)); echo "FAIL: $1: got [$2] want [$3]"; fi; }

mkdir -p "$tmp/bin" "$tmp/home/.config/karchy" "$tmp/dotfiles" "$tmp/state"
# Nothing of the running desktop is reached: no settings, signals or services.
for name in gsettings pkill pgrep systemctl karchy-notification-send karchy-shell; do
  printf '#!/bin/bash\nexit 1\n' >"$tmp/bin/$name"
done
chmod +x "$tmp"/bin/*
export PATH="$tmp/bin:$root/bin:$PATH" KARCHY_PATH=$root HOME=$tmp/home XDG_CONFIG_HOME=$tmp/home/.config \
  XDG_STATE_HOME=$tmp/state XDG_RUNTIME_DIR=$tmp LANG=C LC_ALL=C

# ---- the text size, with shell.toml kept in a dotfiles folder
link=$HOME/.config/karchy/shell.toml
printf '[bar]\nposition = "top"\n' >"$tmp/dotfiles/shell.toml"
ln -s "$tmp/dotfiles/shell.toml" "$link"
karchy-display-text-size 16 >/dev/null 2>&1
check "text size: the file is still a link" "$(readlink "$link")" "$tmp/dotfiles/shell.toml"
check "text size: the size is in the file it points at" "$(cat "$tmp/dotfiles/shell.toml")" '[bar]
position = "top"

[font]
base-size = 16'
karchy-display-text-size reset >/dev/null 2>&1
check "text size reset: still a link" "$(readlink "$link")" "$tmp/dotfiles/shell.toml"
check "text size reset: the size is gone from the file it points at" "$(grep -c base-size "$tmp/dotfiles/shell.toml")" "0"
check "nothing is left beside either file" "$(find "$HOME/.config/karchy" "$tmp/dotfiles" -name 'shell.toml.*' | wc -l)" "0"

echo "linked-configs: $pass passed, $failures failed"
((failures == 0))
