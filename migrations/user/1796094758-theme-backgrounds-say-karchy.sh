# The karchy background of every theme was Omarchy's name under a new file
# name; it is karchy's logo now (D-214), and lumon's background with Omarchy's
# name on it is gone. The theme in use is a copy in the home, made when it was
# chosen, so the old pictures would stay there until the next theme change.
# This puts the new ones into the copy and redraws the desktop when it shows
# one of them. A picture the person put under the same name in their own
# ~/.config/karchy/themes/<theme> is theirs and stays.
state=$HOME/.local/state/karchy/current
name=$(cat "$state/theme.name" 2>/dev/null || true)
[[ -n $name && -d $state/theme/backgrounds ]] || exit 0
stock=${KARCHY_PATH:-/usr/share/karchy}/themes/$name/backgrounds
own=$HOME/.config/karchy/themes/$name/backgrounds

shown=$(readlink "$state/background" 2>/dev/null || true)
redraw=false

for new in "$stock"/*karchy*; do
  [[ -f $new ]] || continue
  file=${new##*/}
  [[ ! -e $own/$file ]] || continue
  cmp -s "$new" "$state/theme/backgrounds/$file" && continue
  cp -f "$new" "$state/theme/backgrounds/$file"
  [[ $shown != "$state/theme/backgrounds/$file" ]] || redraw=true
done

# Omarchy's own file, by its content: a person's picture of that name stays.
gone=$state/theme/backgrounds/02-opinions-equally.webp
if [[ $name == lumon && -f $gone && ! -e $stock/${gone##*/} ]] &&
  [[ $(sha256sum "$gone" | cut -d' ' -f1) == ecf20fa95f659643fb37e05910b92e82195aa673f3c58a2a51e20ce1127dc7c5 ]]; then
  rm -f "$gone"
  if [[ $shown == "$gone" ]]; then
    shown=$(find "$state/theme/backgrounds" -maxdepth 1 -type f \( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' -o -iname '*.webp' \) | sort | head -n 1)
    [[ -z $shown ]] || ln -nsf "$shown" "$state/background"
    redraw=true
  fi
fi

# The shell keeps a picture by its path; setInstant reads the file again.
# Outside a session there is no shell, and the next one reads the new file.
if [[ $redraw == true && -n $shown ]]; then
  timeout 5 karchy-shell -q background setInstant "$shown" >/dev/null 2>&1 || true
fi
