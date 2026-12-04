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
if [[ -n ${TWINS:-} ]]; then
  echo '[{"name":"Virtual-1","description":"Red Hat Inc. QEMU Monitor"},{"name":"Virtual-2","description":"Red Hat Inc. QEMU Monitor"}]'
else
  echo '[{"name":"DP-1","description":"LG Electronics LG HDR WQHD 0x000691FD"},{"name":"DP-3","description":"LG Electronics 38GL950G #ASPjok0DoVjd"}]'
fi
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

# Two monitors that describe themselves alike (QEMU's two heads, no serial)
# each keep their own picture, keyed with the port.
qemu="Red Hat Inc. QEMU Monitor"
TWINS=1 bg picture Virtual-2 "$work/pics/lake.jpg" >/dev/null
is "a twin's picture is kept under its description and port" "$(jq -c --arg q "$qemu" '.displays | with_entries(select(.key | startswith($q)))' "$file")" "{\"$qemu (Virtual-2)\":\"$work/pics/lake.jpg\"}"
TWINS=1 bg forget Virtual-2 >/dev/null
is "…and forgotten by its port" "$(jq -c '.displays | keys' "$file")" "[\"$lg\"]"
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

# A display's own picture is a still: the picker offers no videos
# (karchy-menu-images --stills), and a refusal reaches the caller.
mkdir -p "$work/menu/d" "$work/menu/bin"
cp "$work/pics/lake.jpg" "$work/menu/d/a.jpg"; : >"$work/menu/d/b.mp4"
cat >"$work/menu/bin/ffmpegthumbnailer" <<'STUB'
#!/bin/bash
while (( $# )); do [[ $1 == -o ]] && : >"$2"; shift; done
STUB
chmod 755 "$work/menu/bin/ffmpegthumbnailer"
rows() { PATH=$work/menu/bin:$PATH XDG_CACHE_HOME=$work/menu/cache karchy-menu-images --print-rows "$@" "$work/menu/d" | cut -f1 | sed 's#.*/##' | tr '\n' ' '; }
is "the picker offers pictures and videos" "$(rows)" "a.jpg b.mp4 "
is "…and with --stills pictures only" "$(rows --stills)" "a.jpg "
cat >"$work/menu/bin/karchy-menu-images" <<STUB
#!/bin/bash
echo "\$*" >"$work/menu/args"
cat "$work/menu/answer"
STUB
chmod 755 "$work/menu/bin/karchy-menu-images"
echo "$work/pics/lake.jpg" >"$work/menu/answer"
PATH=$work/menu/bin:$PATH karchy-theme-bg-switcher --display DP-1 >/dev/null 2>&1
is "the display's picker asks for stills and sets the one chosen" "$(grep -c -- --stills "$work/menu/args") $(q '.displays | length')" "1 1"
bg forget DP-1 >/dev/null
echo "$work/pics/clip.mp4" >"$work/menu/answer"
err=$(PATH=$work/menu/bin:$PATH karchy-theme-bg-switcher --display DP-1 2>&1 >/dev/null); code=$?
is "a video for a display: refused, with why, for Settings to show" "$code $(q '.displays | length') $err" \
  "1 0 A display's own background is a picture; a video is set for every display"
PATH=$work/menu/bin:$PATH karchy-theme-bg-switcher >/dev/null 2>&1
is "the picker for every display offers videos too" "$(grep -c -- --stills "$work/menu/args")" "0"

# Changes at once (Settings' controls, the display picker, a theme switch)
# take turns: none is lost.
bg mode picture >/dev/null; bg every 1800 >/dev/null; bg shuffle off >/dev/null; bg album theme >/dev/null
for round in 1 2 3; do
  bg every 600 >/dev/null & bg shuffle on >/dev/null & bg picture DP-1 "$work/pics/lake.jpg" >/dev/null & bg album "$work/pics" >/dev/null &
  wait
  is "changes at once all kept ($round)" "$(q '[.every, .shuffle, (.displays | length), .album]')" "[600,true,1,\"$work/pics\"]"
  bg every 1800 >/dev/null; bg shuffle off >/dev/null; bg forget DP-1 >/dev/null; bg album theme >/dev/null
done

# A slideshow shows pictures: a video background gives way to the album's
# first picture, and the displays keep their own pictures for afterwards.
mkdir -p "$work/album" "$work/videos" "$HOME/.local/state/karchy/current/theme/backgrounds"
cp "$work/pics/lake.jpg" "$work/album/b.jpg"; cp "$work/pics/lake.jpg" "$work/album/a.png"; : >"$work/album/c.mp4"
cp "$work/pics/lake.jpg" "$HOME/.local/state/karchy/current/theme/backgrounds/1-theme.jpg"
printf '#!/bin/bash\necho "$*" >>"%s"\n' "$work/shell-calls" >"$work/bin/karchy-shell"
karchy-theme-bg-set "$work/pics/clip.mp4" >/dev/null 2>&1
bg picture DP-1 "$work/pics/lake.jpg" >/dev/null
bg album "$work/album" >/dev/null
: >"$work/shell-calls"
bg mode slideshow >/dev/null
is "slideshow over a video: the album's first picture becomes the background" \
  "$(q '[.mode, .background, (.displays | length)]')" "[\"slideshow\",\"$work/album/a.png\",1]"
is "…and the shell is told" "$(cat "$work/shell-calls")" "-q background set $work/album/a.png"
bg mode picture >/dev/null
karchy-theme-bg-set "$work/pics/clip.mp4" >/dev/null 2>&1
bg album "$work/videos" >/dev/null
bg mode slideshow >/dev/null
is "an album without pictures: the theme's first one" "$(q '[.mode, .background]')" "[\"slideshow\",\"$HOME/.local/state/karchy/current/theme/backgrounds/1-theme.jpg\"]"
bg mode picture >/dev/null
karchy-theme-bg-set "$work/pics/clip.mp4" >/dev/null 2>&1
rm "$HOME/.local/state/karchy/current/theme/backgrounds/1-theme.jpg"
err=$(karchy-settings-background mode slideshow 2>&1 >/dev/null); code=$?
is "no pictures anywhere: refused, the video stays" "$code $(q '[.mode, .background]')" "1 [\"picture\",\"$work/pics/clip.mp4\"]"
is "…saying why" "$err" "No pictures for a slideshow: the album and the theme's backgrounds have none."
bg mode slideshow >/dev/null 2>&1
karchy-theme-bg-set "$work/pics/lake.jpg" >/dev/null 2>&1
: >"$work/shell-calls"
bg mode slideshow >/dev/null
is "a picture background stays as it is" "$(q '[.mode, .background]')$(cat "$work/shell-calls")" "[\"slideshow\",\"$work/pics/lake.jpg\"]"

# A theme switch during a slideshow brings one of the theme's pictures, not
# the video it would otherwise bring back (karchy-theme-set).
theme=$work/theme
mkdir -p "$theme/backgrounds"
: >"$theme/backgrounds/0-clip.mp4"; : >"$theme/backgrounds/1-hill.jpg"
choose() {
  ( THEME_NAME=none CURRENT_THEME_PATH=$theme PREVIOUS_THEME_NAME=other CURRENT_BACKGROUND_LINK=$work/none
    theme_background_state_file() { echo "$work/remembered"; }
    eval "$(sed -n -e '/^is_video_path() {/,/^}/p' -e '/^choose_theme_background() {/,/^}/p' "$root/bin/karchy-theme-set")"
    choose_theme_background && echo "$CHOSEN_THEME_BACKGROUND" )
}
echo "$theme/backgrounds/0-clip.mp4" >"$work/remembered"
bg mode picture >/dev/null
is "a theme switch brings back the video it had" "$(choose)" "$theme/backgrounds/0-clip.mp4"
bg mode slideshow >/dev/null
is "…but during a slideshow one of its pictures" "$(choose)" "$theme/backgrounds/1-hill.jpg"
rm "$theme/backgrounds/1-hill.jpg"
is "…or the video, where it has no picture" "$(choose)" "$theme/backgrounds/0-clip.mp4"
grep -q 'is_video_path "$new_background"' "$root/bin/karchy-theme-set" && grep -q 'clear-displays --picture' "$root/bin/karchy-theme-set"
is "…which ends the slideshow, as a video set for every display does" "$?" 0

(( fails )) || echo "settings-background: all as expected"
exit "$fails"
