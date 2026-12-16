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
err=$(karchy-settings-background picture all "$work/pics/clip.mp4" 2>&1 >/dev/null); code=$?
is "…and for every display, saying why" "$code $err" "1 A video can't be a background; choose a picture"
err=$(karchy-theme-bg-set "$work/pics/clip.mp4" 2>&1); code=$?
is "karchy theme bg set refuses a video too" "$code $err $(readlink "$HOME/.local/state/karchy/current/background")" \
  "1 A video can't be a background; choose a picture "
: >"$work/pics/page.pdf"
err=$(karchy-theme-bg-set "$work/pics/page.pdf" 2>&1); is "…and a file that isn't a picture" "$? $err" "1 A background is a JPEG, PNG, WebP, BMP or GIF picture"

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

# Backgrounds are pictures: the pickers offer no videos (karchy-menu-images
# --stills), and a refusal reaches the caller.
mkdir -p "$work/menu/d" "$work/menu/bin"
cp "$work/pics/lake.jpg" "$work/menu/d/a.jpg"; : >"$work/menu/d/b.mp4"
cat >"$work/menu/bin/ffmpegthumbnailer" <<'STUB'
#!/bin/bash
while (( $# )); do [[ $1 == -o ]] && : >"$2"; shift; done
STUB
chmod 755 "$work/menu/bin/ffmpegthumbnailer"
rows() { PATH=$work/menu/bin:$PATH XDG_CACHE_HOME=$work/menu/cache karchy-menu-images --print-rows "$@" "$work/menu/d" | cut -f1 | sed 's#.*/##' | tr '\n' ' '; }
is "the picker offers pictures and videos (a theme's preview)" "$(rows)" "a.jpg b.mp4 "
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
  "1 0 A video can't be a background; choose a picture"
PATH=$work/menu/bin:$PATH karchy-theme-bg-switcher >/dev/null 2>&1
is "the picker for every display offers pictures only" "$(grep -c -- --stills "$work/menu/args")" "1"

# Changes at once (Settings' controls, the display picker, a theme switch)
# take turns: none is lost.
bg mode picture >/dev/null; bg every 1800 >/dev/null; bg shuffle off >/dev/null; bg album theme >/dev/null
for round in 1 2 3; do
  bg every 600 >/dev/null & bg shuffle on >/dev/null & bg picture DP-1 "$work/pics/lake.jpg" >/dev/null & bg album "$work/pics" >/dev/null &
  wait
  is "changes at once all kept ($round)" "$(q '[.every, .shuffle, (.displays | length), .album]')" "[600,true,1,\"$work/pics\"]"
  bg every 1800 >/dev/null; bg shuffle off >/dev/null; bg forget DP-1 >/dev/null; bg album theme >/dev/null
done

# A theme switch brings one of the theme's pictures: never a video, not even
# one it had remembered from before (karchy-theme-set).
theme=$work/theme
mkdir -p "$theme/backgrounds"
: >"$theme/backgrounds/0-clip.mp4"; : >"$theme/backgrounds/1-hill.jpg"
choose() {
  ( THEME_NAME=none CURRENT_THEME_PATH=$theme PREVIOUS_THEME_NAME=other CURRENT_BACKGROUND_LINK=$work/none
    theme_background_state_file() { echo "$work/remembered"; }
    eval "$(sed -n -e '/^is_still_path() {/,/^}/p' -e '/^choose_theme_background() {/,/^}/p' "$root/bin/karchy-theme-set")"
    choose_theme_background && echo "$CHOSEN_THEME_BACKGROUND" )
}
echo "$theme/backgrounds/0-clip.mp4" >"$work/remembered"
is "a theme switch brings a picture, not the video it remembered" "$(choose)" "$theme/backgrounds/1-hill.jpg"
: >"$theme/backgrounds/2-sky.png"; echo "$theme/backgrounds/2-sky.png" >"$work/remembered"
is "…and the picture it remembered" "$(choose)" "$theme/backgrounds/2-sky.png"
rm "$theme/backgrounds/1-hill.jpg" "$theme/backgrounds/2-sky.png"
is "…and nothing from a theme with videos only" "$(choose)" ""
grep -q 'clear-displays --picture' "$root/bin/karchy-theme-set"
is "…which keeps the slideshow" "$?" 1

# The pictures of the transition are removed 3 seconds later, behind the
# switch: a caller that reads the switch's output (a script, a migration)
# gets it at once, not when that cleanup ends.
: >"$theme/backgrounds/3-dune.jpg"
switch() {
  ( CHOSEN_THEME_BACKGROUND=$theme/backgrounds/3-dune.jpg OLD_BACKGROUND_SNAPSHOT=$work/old.png
    PREPARED_BACKGROUND_SNAPSHOT="" PREPARED_BACKGROUND="" CURRENT_BACKGROUND_LINK=$work/link
    colors_payload="" shell_payload=""
    : >"$OLD_BACKGROUND_SNAPSHOT"
    shell_ipc() { :; }
    snapshot_background_path() { : >"$work/next.png"; echo "$work/next.png"; }
    karchy-settings-background() { :; }
    eval "$(sed -n '/^set_theme_background() {/,/^}/p' "$root/bin/karchy-theme-set")"
    set_theme_background
    echo switched )
}
started=$(date +%s%N)
answer=$(switch)
took=$(( ($(date +%s%N) - started) / 1000000 ))
is "a theme switch answers before its transition pictures are removed" "$answer $((took < 2000 ? 1 : 0))" "switched 1"
is "…and has set the background" "$(readlink "$work/link")" "$theme/backgrounds/3-dune.jpg"

# The person's migration: a video background becomes the theme's first
# picture, a video a theme remembered is forgotten, and a picture background
# is left as it is.
migration=$(ls "$root"/migrations/user/*-background-video-to-picture.sh)
migrate() { bash -euo pipefail "$migration"; }
st=$HOME/.local/state/karchy
rm -rf "$st/current/theme" "$st/theme-backgrounds"
mkdir -p "$st/current/theme/backgrounds" "$st/theme-backgrounds" "$HOME/.config/karchy/backgrounds/nulifyer"
echo nulifyer >"$st/current/theme.name"
: >"$st/current/theme/backgrounds/2-b.png"; : >"$st/current/theme/backgrounds/1-a.jpg"; : >"$st/current/theme/backgrounds/0-intro.mp4"
: >"$HOME/.config/karchy/backgrounds/nulifyer/0-mine.jpg"
echo "$work/pics/clip.mp4" >"$st/theme-backgrounds/nulifyer"; echo "$work/pics/lake.jpg" >"$st/theme-backgrounds/other"
ln -nsf "$work/pics/clip.mp4" "$st/current/background"
: >"$work/shell-calls"; printf '#!/bin/bash
echo "$*" >>"%s"
' "$work/shell-calls" >"$work/bin/karchy-shell"
migrate; is "migration: a video background becomes the theme's first picture" "$? $(readlink "$st/current/background")" "0 $st/current/theme/backgrounds/1-a.jpg"
is "…the shell is told" "$(cat "$work/shell-calls")" "-q background set $st/current/theme/backgrounds/1-a.jpg"
is "…a remembered video is forgotten, a remembered picture kept" "$(ls "$st/theme-backgrounds")" "other"
migrate; is "…run again, nothing changes" "$? $(readlink "$st/current/background")" "0 $st/current/theme/backgrounds/1-a.jpg"
rm "$st/current/theme/backgrounds/"*.{jpg,png}; ln -nsf "$work/pics/clip.mp4" "$st/current/background"
migrate; is "…a theme with no picture of its own: one added for it" "$? $(readlink "$st/current/background")" "0 $HOME/.config/karchy/backgrounds/nulifyer/0-mine.jpg"
rm -rf "$HOME/.config/karchy/backgrounds/nulifyer" "$st/current/theme.name"; ln -nsf "$work/pics/clip.mp4" "$st/current/background"
migrate; is "…no picture anywhere: the link stays" "$? $(readlink "$st/current/background")" "0 $work/pics/clip.mp4"
rm -f "$st/current/background"
migrate; is "…no background link: nothing to do" "$?" 0

(( fails )) || echo "settings-background: all as expected"
exit "$fails"
