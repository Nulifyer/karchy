#!/bin/bash
# karchy-settings-background (D-299): Settings › Appearance › Background's
# command, on a made-up home with a stand-in Hyprland (two monitors) and no
# shell. Usage: tests/settings-background.sh
set -u
root=$(cd "$(dirname "$0")/.." && pwd)
command -v jq >/dev/null || { echo "settings-background: jq is needed"; exit 2; }
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work"/{bin,home,pics} "$work/home/.local/state/karchy/current"
cat >"$work/bin/hyprctl" <<'STUB'
#!/bin/bash
echo '[{"name":"DP-1","description":"LG Electronics LG HDR WQHD 0x000691FD"},{"name":"DP-3","description":"LG Electronics 38GL950G #ASPjok0DoVjd"}]'
STUB
printf '#!/bin/bash\nexit 0\n' >"$work/bin/karchy-shell"
chmod 755 "$work"/bin/*
cp "$root/themes/nulifyer/backgrounds/1-everest-dusk.jpg" "$work/pics/lake.jpg"
: >"$work/pics/clip.mp4"
export HOME=$work/home KARCHY_PATH=$root PATH=$work/bin:$root/bin:/usr/bin
unset XDG_CONFIG_HOME XDG_STATE_HOME
file=$HOME/.config/karchy/background.json
lg="LG Electronics 38GL950G #ASPjok0DoVjd"

fails=0
is() { if [[ $2 == "$3" ]]; then echo "ok   $1"; else echo "FAIL $1: got [$2], want [$3]"; fails=1; fi; }
bg() { karchy-settings-background "$@" 2>/dev/null; }
q() { bg status | jq -c "$1"; }

is "karchy's default: a picture, the theme's album, 30 minutes, in order" "$(q '[.mode, .album, .every, .shuffle, .displays]')" '["picture","",1800,false,{}]'

bg picture DP-3 "$work/pics/lake.jpg" >/dev/null
is "a display's own picture, by its connector, saved under its monitor's key" "$(jq -c '.displays' "$file")" "{\"$lg\":\"$work/pics/lake.jpg\"}"
bg picture DP-1 "$work/pics/clip.mp4" >/dev/null; is "a video is refused for one display" "$?" 1
bg picture HDMI-A-9 "$work/pics/lake.jpg" >/dev/null; is "a display that isn't there is refused" "$?" 1
bg forget DP-3 >/dev/null
is "forget: back to every display's background (nothing left to write)" "$(cat "$file")" "{}"

bg mode slideshow >/dev/null; bg every 600 >/dev/null; bg shuffle on >/dev/null; bg album "$work/pics" >/dev/null
is "a slideshow: album, every, shuffle" "$(q '[.mode, .album, .every, .shuffle]')" "[\"slideshow\",\"$work/pics\",600,true]"
bg every 45 >/dev/null; is "every takes Windows' choices only" "$? $(q .every)" "1 600"
bg album "$work/none" >/dev/null; is "an album that isn't a folder is refused" "$?" 1
bg album theme >/dev/null; is "album theme: the theme's backgrounds" "$(q .album)" '""'

bg picture "$lg" "$work/pics/lake.jpg" >/dev/null
is "a display's picture, by its key, also ends the slideshow" "$(q '[.mode, (.displays | length)]')" '["picture",1]'
bg clear-displays
is "clear-displays (a theme switch) drops them, the rest stays" "$(jq -c '[.displays, .every, .shuffle]' "$file")" '[null,600,true]'

bg mode slideshow >/dev/null
bg picture DP-1 "$work/pics/lake.jpg" >/dev/null
bg mode slideshow >/dev/null
bg picture all "$work/pics/lake.jpg" >/dev/null
is "picture all: every display, the link moves, own pictures and the slideshow go" \
  "$(q '[.mode, (.displays | length), .background]')" "[\"picture\",0,\"$work/pics/lake.jpg\"]"
is "…as karchy-theme-bg-set does from anywhere" "$(readlink "$HOME/.local/state/karchy/current/background")" "$work/pics/lake.jpg"

(( fails )) || echo "settings-background: all as expected"
exit "$fails"
