#!/bin/bash

# The file of every app and device icon, one a name, as the icon theme would
# give it: the menu shows the icon the overview, the window switcher and Task
# manager show, which ask Qt. The menu asks this list, which is read again
# each time the menu opens, so an app installed a moment ago has its icon.
#
# Usage: icon-index.sh [size] [scale]
#   size    the size the icon is drawn at (16)
#   scale   the screen's scale, a whole number (1)
#
# A name is looked for in the theme in use (GNOME's icon-theme setting), then
# in the themes it inherits from, then in hicolor, where an app installs its
# own icon; a theme's folder in the home folder comes before the system's.
# After those come the other installed themes by name, then pictures outside
# any theme (the icon folders themselves and pixmaps). Only the apps and
# devices folders are read: a look through all of a theme takes an app named
# "zoom" for the zoom action.
#
# In a theme that draws an icon for several sizes, the drawing made for this
# size and scale is taken (16x16 at scale 1, 16x16@2x at scale 2); without
# one, a scalable drawing, then one with as many pixels, then the smallest
# larger one, then the largest smaller one. At the same size an SVG comes
# before a PNG. A folder that is a link counts as the theme it is linked
# from, as Papirus-Dark's apps are Papirus's.

size=${1:-16}
scale=${2:-1}
[[ $size =~ ^[1-9][0-9]*$ ]] || size=16
[[ $scale =~ ^[1-9][0-9]*$ ]] || scale=1

bases=("$HOME/.icons" "${XDG_DATA_HOME:-$HOME/.local/share}/icons")
pixmaps=()
IFS=":" read -ra data_dirs <<<"${XDG_DATA_DIRS:-/usr/local/share:/usr/share}"
for dir in "${data_dirs[@]}"; do
  [[ -z $dir ]] && continue
  bases+=("$dir/icons")
  pixmaps+=("$dir/pixmaps")
done

# The theme in use and the themes it inherits from, each once, the theme
# before its parents.
chain=()
declare -A chained
add_theme() {
  local theme=$1 base parent
  local -a parents
  [[ -z $theme || $theme == hicolor || -n ${chained[$theme]:-} ]] && return
  chained[$theme]=1
  chain+=("$theme")
  for base in "${bases[@]}"; do
    [[ -r $base/$theme/index.theme ]] || continue
    IFS="," read -ra parents < <(sed -n 's/^Inherits=//p' "$base/$theme/index.theme" | head -n 1)
    for parent in "${parents[@]}"; do
      add_theme "$parent"
    done
    break
  done
}
theme=$(gsettings get org.gnome.desktop.interface icon-theme 2>/dev/null)
theme=${theme#\'}
add_theme "${theme%\'}"
chain+=(hicolor)

# A theme's apps and devices folders, laid out 48x48/apps or apps/48, then the
# folders of pictures outside any theme. The folders are named here and not
# walked to, and what a folder counts for is worked out once a folder: a walk
# through every theme, or that work once a file, takes seconds.
shopt -s nullglob
found=()
for base in "${bases[@]}"; do
  [[ -d $base ]] || continue
  found+=("$base"/*/*/apps/ "$base"/*/*/devices/ "$base"/*/apps/*/ "$base"/*/devices/*/ "$base")
done
for dir in "${pixmaps[@]}"; do
  [[ -d $dir ]] && found+=("$dir")
done
((${#found[@]})) || exit 0

# A folder that is another's by a link is read once outside the themes looked
# in first: Papirus-Light's apps are Papirus's, and so are Papirus-Dark's,
# which are read as the theme in use.
mapfile -t real < <(readlink -f -- "${found[@]}")
dirs=()
declare -A read_already
for looked_in_first in 1 0; do
  for index in "${!found[@]}"; do
    dir=${found[index]}
    theme=""
    for base in "${bases[@]}"; do
      [[ $dir == "$base"/*/* ]] || continue
      theme=${dir#"$base"/}
      theme=${theme%%/*}
      break
    done
    if [[ -n $theme && ( $theme == hicolor || -n ${chained[$theme]:-} ) ]]; then
      ((looked_in_first)) || continue
    else
      ((looked_in_first)) && continue
      [[ -n ${read_already[${real[index]}]:-} ]] && continue
    fi
    read_already[${real[index]}]=1
    dirs+=("$dir")
  done
done

# "<folder> <file>"
find "${dirs[@]}" -maxdepth 1 -xtype f \( -name "*.svg" -o -name "*.png" \) -printf "%h\t%f\n" 2>/dev/null |
  ICON_THEMES=$(IFS=/; echo "${chain[*]}") ICON_BASES=$(IFS=$'\n'; echo "${bases[*]}") \
    awk -F "\t" -v size="$size" -v scale="$scale" '
  BEGIN {
    themes = split(ENVIRON["ICON_THEMES"], names, "/")
    for (i = 1; i <= themes; i++) place[names[i]] = i
    places = split(ENVIRON["ICON_BASES"], base, "\n")
    pixels = size * scale
  }
  # How early a folder is looked in, as text that sorts: the place of its
  # theme, the theme, the place of its base folder, how well it fits.
  function order(dir,    i, under, slash, theme, inside, theme_place, base_place, part, made_for, made_scale, has, fit) {
    sub(/\/+$/, "", dir)
    base_place = places + 1
    under = ""
    for (i = 1; i <= places; i++)
      if (index(dir, base[i] "/") == 1) { base_place = i; under = substr(dir, length(base[i]) + 2); break }
    gsub(/\/+/, "/", under)
    slash = index(under, "/")
    theme = slash ? substr(under, 1, slash - 1) : ""
    inside = slash ? substr(under, slash) "/" : ""
    if (theme == "") theme_place = themes + 2
    else theme_place = (theme in place) ? place[theme] : themes + 1

    # What the folder is for: 16x16, 16x16@2x (drawn for 16 at scale 2) or
    # apps/16; none of them is a scalable drawing.
    made_for = 0
    made_scale = 1
    if (match(inside, /\/[0-9]+(x[0-9]+)?(@[0-9]+x?)?\//)) {
      part = substr(inside, RSTART + 1, RLENGTH - 2)
      made_for = part + 0
      if (match(part, /@[0-9]+/)) made_scale = substr(part, RSTART + 1) + 0
    }
    has = made_for * made_scale
    if (made_for == 0) fit = 1
    else if (made_for == size && made_scale == scale) fit = 0
    else if (has == pixels) fit = 2
    else if (has > pixels) fit = 3 + has - pixels
    else fit = 50000 + pixels - has
    return sprintf("%04d\t%s\t%04d\t%06d", theme_place, theme, base_place, fit)
  }
  {
    if (!($1 in orders)) orders[$1] = order($1)
    dot = length($2) - 3
    name = substr($2, 1, dot - 1)
    # An SVG before a PNG in the same folder.
    key = orders[$1] (substr($2, dot) == ".png" ? "\t1\t" : "\t0\t") $1 "/" $2
    if (!(name in best) || key < best[name]) { best[name] = key; file[name] = $1 "/" $2 }
  }
  END { for (name in file) print file[name] }
'
