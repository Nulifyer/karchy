#!/bin/bash
# The icon theme karchy writes into the home folder (karchy-theme-set-gnome)
# shows LocalSend with its own logo in place of Papirus' drawing: a link to
# the icon the app installs, under every name Papirus has for it, in a folder
# the theme lists for apps of any size; the menu's list of icons
# (shell/services/icon-index.sh) takes it when the app is installed and
# Papirus' drawing when it isn't; the folder icons are still there.
# Usage: tests/theme-own-icons.sh
#
# Reads the Papirus on this computer and passes without one (GitHub's runner
# has none). Changes nothing on the machine: a made-up home, and a gsettings
# that keeps what it is told in the sandbox.
set -u
root=$(cd "$(dirname "$0")/.." && pwd)
if [[ ! -d /usr/share/icons/Papirus-Dark ]]; then
  echo "theme-own-icons: skipped, Papirus is not installed here"
  exit 0
fi
sandbox=$(mktemp -d)
trap 'rm -rf "$sandbox"' EXIT
mkdir -p "$sandbox/bin" "$sandbox/home/.local/state/karchy/current/theme" "$sandbox/home/.local/share"
export HOME=$sandbox/home XDG_DATA_HOME=$sandbox/home/.local/share XDG_DATA_DIRS=/usr/share
export DBUS_SESSION_BUS_ADDRESS=unix:path=$sandbox/no-bus SANDBOX=$sandbox
export PATH=$sandbox/bin:$root/bin:$PATH
cp "$root/themes/nulifyer/colors.toml" "$HOME/.local/state/karchy/current/theme/"
cat >"$sandbox/bin/gsettings" <<'GSETTINGS'
#!/bin/bash
# get answers what was set last; set keeps it.
if [[ $1 == get ]]; then
  echo "'$(cat "$SANDBOX/$3" 2>/dev/null)'"
elif [[ $1 == set ]]; then
  echo "$4" >"$SANDBOX/$3"
fi
GSETTINGS
chmod +x "$sandbox/bin/gsettings"

failed=0
fail() {
  echo "FAIL $*"
  failed=1
}

"$root/bin/karchy-theme-set-gnome" || fail "karchy-theme-set-gnome exits $?"
name=$(cat "$sandbox/icon-theme" 2>/dev/null)
theme=$XDG_DATA_HOME/icons/$name
[[ $name == karchy-icons-a ]] || fail "the icon theme is '$name', expected karchy-icons-a"

own=/usr/share/icons/hicolor/256x256/apps/localsend.png
for icon in localsend localsend_app org.localsend.localsend_app; do
  [[ $(readlink "$theme/scalable/apps/$icon.png") == "$own" ]] ||
    fail "$icon.png links to '$(readlink "$theme/scalable/apps/$icon.png")', expected $own"
  [[ -e /usr/share/icons/Papirus/48x48/apps/$icon.svg ]] || fail "Papirus has no $icon to stand in for"
done
grep -q '^Directories=.*scalable/apps' "$theme/index.theme" || fail "index.theme does not list scalable/apps"
grep -A4 '^\[scalable/apps\]' "$theme/index.theme" | grep -q '^Context=Applications' || fail "scalable/apps is not for apps"
grep -q '^Inherits=Papirus-Dark,hicolor' "$theme/index.theme" || fail "the theme does not inherit Papirus-Dark"
[[ -f $theme/48x48/places/folder-blue.svg ]] || fail "the folder icons are gone"

picked=$("$root/shell/services/icon-index.sh" 16 1 | grep -E '/localsend\.(svg|png)$')
if [[ -e $own ]]; then
  expected=$theme/scalable/apps/localsend.png
else
  expected=/usr/share/icons/Papirus-Dark/16x16/apps/localsend.svg
fi
[[ $picked == "$expected" ]] || fail "the menu's icon for LocalSend is '$picked', expected $expected"

# The next theme change writes the other name and removes this one.
"$root/bin/karchy-theme-set-gnome" || fail "the second karchy-theme-set-gnome exits $?"
[[ $(cat "$sandbox/icon-theme") == karchy-icons-b ]] || fail "the second icon theme is '$(cat "$sandbox/icon-theme")'"
[[ -L $XDG_DATA_HOME/icons/karchy-icons-b/scalable/apps/localsend.png ]] || fail "the second theme has no LocalSend link"
[[ ! -e $theme ]] || fail "the first theme is still there"

((failed)) && exit 1
echo "theme-own-icons ok"
