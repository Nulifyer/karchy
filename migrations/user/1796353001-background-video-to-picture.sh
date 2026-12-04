# Backgrounds are pictures (D-299): the desktop draws stills only, so a video
# set as the background showed nothing new. A background that is a video
# becomes the theme's first picture (its own backgrounds, else those added for
# it), and a video a theme remembered as its background is forgotten, so a
# theme switch brings a picture.
state=$HOME/.local/state/karchy
link=$state/current/background

is_video() {
  [[ ${1,,} =~ \.(mp4|m4v|mov|webm|mkv|avi)$ ]]
}

for remembered in "$state"/theme-backgrounds/*; do
  [[ -f $remembered ]] || continue
  is_video "$(head -n 1 "$remembered")" && rm -f "$remembered"
done

[[ -L $link ]] || exit 0
is_video "$(readlink "$link")" || exit 0

theme=$(cat "$state/current/theme.name" 2>/dev/null) || theme=""
picture=""
for folder in "$state/current/theme/backgrounds" "${XDG_CONFIG_HOME:-$HOME/.config}/karchy/backgrounds/$theme"; do
  [[ -d $folder ]] || continue
  picture=$(find -L "$folder" -maxdepth 1 -type f \
    \( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' -o -iname '*.gif' -o -iname '*.bmp' -o -iname '*.webp' \) \
    2>/dev/null | sort | head -n 1) || true
  [[ -z $picture ]] || break
done
# A theme without a picture: the link is left as it is.
[[ -n $picture ]] || exit 0

ln -nsf "$picture" "$link"
# The desktop, when it is running, draws it at once.
if command -v karchy-shell >/dev/null; then
  timeout 2 karchy-shell -q background set "$picture" >/dev/null 2>&1 || true
fi
exit 0
