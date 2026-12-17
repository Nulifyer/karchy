#!/bin/bash
# The menu's list of app icons (shell/services/icon-index.sh) names the file
# the icon theme gives for each icon: from the theme in use, then the themes
# it inherits from, then hicolor, then any other theme, then pictures outside
# a theme; the drawing made for the size and the screen's scale; apps and
# devices only; one file a name.
# Usage: tests/icon-index.sh
#
# Changes nothing on the machine: made-up icon folders in a sandbox, and a
# gsettings that names the theme in use.
set -u
root=$(cd "$(dirname "$0")/.." && pwd)
sandbox=$(mktemp -d)
trap 'rm -rf "$sandbox"' EXIT
mkdir -p "$sandbox/bin" "$sandbox/home/.local/share" "$sandbox/usr/share/icons" "$sandbox/usr/share/pixmaps"
export HOME=$sandbox/home XDG_DATA_HOME=$sandbox/home/.local/share XDG_DATA_DIRS=$sandbox/usr/share
export PATH=$sandbox/bin:$PATH
cat >"$sandbox/bin/gsettings" <<'GSETTINGS'
#!/bin/bash
echo "'${ICON_THEME-karchy-icons-a}'"
GSETTINGS
chmod +x "$sandbox/bin/gsettings"

icons=$sandbox/usr/share/icons
mine=$XDG_DATA_HOME/icons
picture() {
  local file
  for file in "$@"; do
    mkdir -p "$(dirname "$file")"
    : >"$file"
  done
}
theme() {
  mkdir -p "$1"
  printf '[Icon Theme]\nName=%s\nInherits=%s\n' "$(basename "$1")" "$2" >"$1/index.theme"
}

# The theme in use is in the home folder, as karchy's is, and inherits from
# Papirus-Dark, whose larger sizes and whose apps are links to Papirus's.
theme "$mine/karchy-icons-a" "Papirus-Dark,hicolor"
theme "$icons/Papirus-Dark" "breeze-dark,hicolor"
theme "$icons/Papirus" "breeze,hicolor"
theme "$icons/Papirus-Light" "breeze,hicolor"
theme "$icons/HighContrast" "hicolor"
theme "$icons/Adwaita" "hicolor"
for size in 16 22 32 64; do
  picture "$icons/Papirus/${size}x${size}/apps/"{player,monitor,sized}.svg
  picture "$icons/Papirus/${size}x${size}/actions/zoom.svg"
done
picture "$icons/Papirus/16x16/devices/printer.svg"
ln -s player.svg "$icons/Papirus/16x16/apps/player-link.svg"
ln -s gone.svg "$icons/Papirus/16x16/apps/broken.svg"
for variant in Papirus-Dark Papirus-Light; do
  mkdir -p "$icons/$variant/16x16" "$icons/$variant/22x22"
  ln -s ../../Papirus/16x16/apps "$icons/$variant/16x16/apps"
  ln -s ../../Papirus/22x22/apps "$icons/$variant/22x22/apps"
  ln -s ../Papirus/32x32 "$icons/$variant/32x32"
  ln -s ../Papirus/64x64 "$icons/$variant/64x64"
  ln -s 16x16 "$icons/$variant/16x16@2x"
done
picture "$icons/Papirus-Dark/16x16/devices/printer.svg"
# An app's own icons, in hicolor: one the theme draws too, and ones it doesn't.
picture "$icons/hicolor/scalable/apps/"{player,own}.svg
picture "$icons/hicolor/"{16x16,48x48,256x256}"/apps/pictures.png"
picture "$icons/hicolor/scalable/apps/exact.svg" "$icons/hicolor/16x16/apps/exact.png"
picture "$icons/hicolor/"{32x32,128x128}"/apps/large.png"
picture "$icons/hicolor/48x48/apps/zoom.png"
picture "$mine/hicolor/64x64/apps/home.png" "$icons/hicolor/64x64/apps/home.png"
# Themes that are not looked in first, a theme laid out apps/48, and pictures
# outside any theme.
picture "$icons/HighContrast/scalable/apps/"{monitor,contrast}.svg
picture "$icons/Adwaita/scalable/apps/contrast.svg"
theme "$icons/breeze" "hicolor"
picture "$icons/breeze/apps/"{16,48}"/breezy.svg"
picture "$sandbox/usr/share/pixmaps/"{old,own}.png "$mine/loose.png"

failed=0
# check <what> <name> <file expected, under the sandbox; "" for none> [size] [scale]
check() {
  local got
  got=$("$root/shell/services/icon-index.sh" "${4:-16}" "${5:-1}" | grep -E "/$2\.(svg|png)$")
  got=${got#"$sandbox"/}
  if [[ $got != "$3" ]]; then
    echo "FAIL $1: $2 is '$got', expected '$3'"
    failed=1
  fi
}

check "the theme's drawing, not the app's own" player usr/share/icons/Papirus-Dark/16x16/apps/player.svg
check "a theme that is looked in, not one that is only installed" monitor usr/share/icons/Papirus-Dark/16x16/apps/monitor.svg
check "a theme's own folder before a linked one" printer usr/share/icons/Papirus-Dark/16x16/devices/printer.svg
check "a link to a picture" player-link usr/share/icons/Papirus-Dark/16x16/apps/player-link.svg
check "a link to nothing" broken ""
check "the drawing for the size" sized usr/share/icons/Papirus-Dark/16x16/apps/sized.svg
check "the drawing for a larger size" sized usr/share/icons/Papirus-Dark/32x32/apps/sized.svg 32
check "the drawing for the size at the screen's scale" sized usr/share/icons/Papirus-Dark/16x16@2x/apps/sized.svg 16 2
check "the smallest drawing that is large enough" sized usr/share/icons/Papirus-Dark/22x22/apps/sized.svg 20
check "the largest drawing when all are smaller" sized usr/share/icons/Papirus-Dark/64x64/apps/sized.svg 128
check "the app's own icon when the theme has none" own usr/share/icons/hicolor/scalable/apps/own.svg
check "the picture for the size" pictures usr/share/icons/hicolor/16x16/apps/pictures.png
check "the smallest picture that is large enough" pictures usr/share/icons/hicolor/48x48/apps/pictures.png 24
check "the picture for the size before a scalable drawing" exact usr/share/icons/hicolor/16x16/apps/exact.png
check "a scalable drawing before a picture of another size" exact usr/share/icons/hicolor/scalable/apps/exact.svg 24
check "a larger picture, the nearest" large usr/share/icons/hicolor/32x32/apps/large.png
check "the home folder's hicolor before the system's" home home/.local/share/icons/hicolor/64x64/apps/home.png
check "an app's icon, not an action's of its name" zoom usr/share/icons/hicolor/48x48/apps/zoom.png
check "a theme that is only installed, the first by name" contrast usr/share/icons/Adwaita/scalable/apps/contrast.svg
check "a theme laid out apps/16" breezy usr/share/icons/breeze/apps/16/breezy.svg
check "a picture outside any theme" old usr/share/pixmaps/old.png
check "a picture in the icon folder itself" loose home/.local/share/icons/loose.png

# Another theme in use: its drawings come first now.
ICON_THEME=HighContrast check "the theme in use changes" monitor usr/share/icons/HighContrast/scalable/apps/monitor.svg
ICON_THEME="" check "no theme in use: hicolor, then the others by name" player usr/share/icons/hicolor/scalable/apps/player.svg

names=$("$root/shell/services/icon-index.sh" | sed 's|.*/||; s|\.[^.]*$||' | sort)
if [[ -n $(uniq -d <<<"$names") ]]; then
  echo "FAIL a name is listed more than once: $(uniq -d <<<"$names" | tr '\n' ' ')"
  failed=1
fi

((failed)) && exit 1
echo "icon-index ok"
