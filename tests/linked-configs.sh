#!/bin/bash
# A config file of the person's that is a link (a dotfiles folder) stays a
# link when a karchy command changes it: the change lands in the file it
# points at. karchy-display-text-size with ~/.config/karchy/shell.toml, in a
# made-up home with stand-ins for GTK's settings, the terminals and the shell,
# and karchy-theme-set-glass with GTK's gtk.css and a linked theme file.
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

# ---- glassy windows, with GTK's gtk.css kept in a dotfiles folder: the
# import is added and taken out again in the file the link points at
mkdir -p "$HOME/.config/gtk-4.0" "$tmp/state/karchy/toggles/hypr" "$tmp/state/karchy/current/theme"
css=$HOME/.config/gtk-4.0/gtk.css
printf 'window { margin: 0; }\n' >"$tmp/dotfiles/gtk.css"
ln -s "$tmp/dotfiles/gtk.css" "$css"
: >"$tmp/state/karchy/toggles/hypr/window-glassy.lua"
karchy-theme-set-glass
check "glass on: the import is in the file gtk.css points at" "$(grep -c 'karchy-glass begin' "$tmp/dotfiles/gtk.css")" "1"
rm "$tmp/state/karchy/toggles/hypr/window-glassy.lua"
karchy-theme-set-glass
check "glass off: gtk.css is still a link" "$(readlink "$css")" "$tmp/dotfiles/gtk.css"
check "glass off: the file it points at is as it was" "$(cat "$tmp/dotfiles/gtk.css")" "window { margin: 0; }"

# A theme file with a section of its own (a theme of the person's whose
# files are links): the lines go in under the section, in the linked file.
theme=$tmp/state/karchy/current/theme
printf '[window]\npadding = { x = 14, y = 14 }\n' >"$tmp/dotfiles/alacritty.toml"
ln -s "$tmp/dotfiles/alacritty.toml" "$theme/alacritty.toml"
: >"$tmp/state/karchy/toggles/hypr/window-glassy.lua"
karchy-theme-set-glass "$theme"
check "glass on: a linked theme file is still a link" "$(readlink "$theme/alacritty.toml")" "$tmp/dotfiles/alacritty.toml"
check "glass on: the opacity is under its section" "$(sed -n 3p "$tmp/dotfiles/alacritty.toml")" "opacity = 0.65"
rm "$tmp/state/karchy/toggles/hypr/window-glassy.lua"
karchy-theme-set-glass "$theme"
check "glass off: the linked theme file is as it was" "$(cat "$tmp/dotfiles/alacritty.toml")" '[window]
padding = { x = 14, y = 14 }'
check "glass off: and still a link" "$(readlink "$theme/alacritty.toml")" "$tmp/dotfiles/alacritty.toml"

echo "linked-configs: $pass passed, $failures failed"
((failures == 0))
