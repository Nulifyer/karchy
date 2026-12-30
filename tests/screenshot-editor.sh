#!/bin/bash
# A screenshot is copied and opens in the editor; closing the editor leaves the
# edited picture on the clipboard, and only Save writes a file (D-387). A
# stand-in Omasnap does what 1.27 does with these arguments, and the clipboard
# is a file.
# Usage: tests/screenshot-editor.sh [repo root]
set -uo pipefail
root=$(realpath "${1:-.}")
pass=0 failures=0
check() { if [[ $2 == "$3" ]]; then pass=$((pass + 1)); else failures=$((failures + 1)); echo "FAIL: $1: got [$2] want [$3]"; fi; }

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export T=$tmp XDG_RUNTIME_DIR=$tmp/run OMASNAP_RECENT_DIR=$tmp/recent
mkdir -p "$tmp/bin" "$tmp/run/omasnap" "$tmp/recent"
cp "$root/bin/karchy-capture-screenshot" "$root/bin/karchy-capture-screenshot-edit" "$tmp/bin/"

cat >"$tmp/bin/omasnap" <<'EOS'
#!/bin/bash
echo "$*" >>"$T/calls"
if [[ $* != *--recent* && $* != *--clipboard* ]]; then
  [[ $PICK == cancel ]] && exit 0
  [[ $* == *--copy* ]] && printf 'taken' >"$T/clip"
  touch "$T/recent/2-$(printf %032d 2).thumb.png"
  omarchy-notification-send "Screenshot copied to clipboard"
  exit 0
fi
[[ $* == *--clipboard* ]] && exit 0
all=$*
pin=${all##*--pin-document }
case $EDIT in
  esc) printf 'edited' >"$pin.preview.png" ;;
  same) printf 'taken' >"$pin.preview.png" ;;
  copy) printf 'edited' | tee "$pin.preview.png" >"$T/clip" ;;
  save) printf 'edited' >"$T/saved.png"; jq -n --arg p "$T/saved.png" '{savedPath: $p}' >"${pin%.png}.json" ;;
  text) printf 'words' >"$T/clip"; printf 'edited' >"$pin.preview.png" ;;
  refuse) exit 1 ;;
esac
# As Omasnap does on its way out: gone unless someone else holds the lock.
exec 8<"$pin"
flock -n -x 8 && rm -f "$pin" "$pin".* "${pin%.png}.json"
exit 0
EOS
printf '#!/bin/bash\ncat "$T/clip"\n' >"$tmp/bin/wl-paste"
printf '#!/bin/bash\ncat >"$T/clip"; echo x >>"$T/puts"\n' >"$tmp/bin/wl-copy"
printf '#!/bin/bash\necho "$*" >>"$T/toasts"\n' >"$tmp/bin/karchy-toast"
printf '#!/bin/bash\necho "$1"\n' >"$tmp/bin/karchy-i18n"
printf '#!/bin/bash\necho DP-1\n' >"$tmp/bin/karchy-hyprland-monitor-focused"
# No editor of the computer running the test counts as open.
printf '#!/bin/bash\nexit 1\n' >"$tmp/bin/pgrep"
cp "$root/system/omarchy-compat/omarchy-notification-send" "$tmp/bin/"
chmod +x "$tmp/bin"/*

run() {
  rm -f "$tmp"/{calls,puts,toasts,saved.png} "$tmp"/recent/*
  touch "$tmp/recent/1-$(printf %032d 1).thumb.png" "$tmp/calls" "$tmp/puts" "$tmp/toasts"
  printf 'before' >"$tmp/clip"
  PICK=$1 EDIT=$2 PATH=$tmp/bin:$PATH karchy-capture-screenshot "${@:3}"
}
clip() { cat "$tmp/clip"; }
lines() { wc -l <"$tmp/$1"; }
PATH=$tmp/bin:$PATH

run take esc region
check "the capture is copied, not saved" "$(head -n 1 "$tmp/calls")" "--notify region --copy"
check "the editor opens on that capture" "$(sed -n 2p "$tmp/calls" | grep -c -- "--handoff-monitor DP-1 --recent $(printf %032d 2) --pin-document $tmp/run/omasnap/pin-[1-9][0-9]*-[1-9][0-9]*-[0-9a-f]\{16\}\.png$")" "1"
check "Esc leaves the edited picture on the clipboard" "$(clip)" "edited"
check "with one toast, none as the editor opened" "$(cat "$tmp/toasts")" "-g copy capture.screenshotCopied"
check "nothing is left behind" "$(ls -A "$tmp/run/omasnap")" ""

run take same
check "Esc without edits keeps the picture and copies nothing again" "$(clip) $(lines puts)" "taken 0"
run take copy
check "the editor's Copy is not copied again" "$(clip) $(lines puts)" "edited 0"
run take save
check "a saved picture is on the clipboard as saved" "$(clip)" "edited"
run take text
check "what was copied meanwhile stays" "$(clip) $(lines puts)" "words 0"
run take refuse
check "an Omasnap that refuses the option still opens an editor" "$(tail -n 1 "$tmp/calls")" "--notify --clipboard"
check "and nothing is left behind" "$(ls -A "$tmp/run/omasnap")" ""
run cancel esc
check "a cancelled capture opens no editor" "$(lines calls) $(clip)" "1 before"
run take esc region copy
check "copy skips the editor" "$(cat "$tmp/calls")" "--notify region --copy"
check "and says so in a toast" "$(cat "$tmp/toasts")" "-g copy capture.screenshotCopied"
run take esc save
check "save skips the editor" "$(cat "$tmp/calls")" "--notify --save"

echo "screenshot-editor: $pass passed, $failures failed"
((failures == 0))
