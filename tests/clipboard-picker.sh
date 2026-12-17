#!/bin/bash
# The clipboard history's picker (shell/plugins/clipboard/PickerCard.qml,
# D-167) drawn offscreen by tools/shell-render through
# tools/shell-render.d/ClipboardGallery.qml, with the pointer used in its
# window. Checks what the pointer has: Copy and Open under the preview act
# on the entry shown and close the picker first, a long entry's preview
# scrolls with the wheel and another entry starts from its top, and Clear
# all asks, clears what is not pinned and is not there when only pinned
# entries are left.
# Needs quickshell; about 30 s.
# Usage: tests/clipboard-picker.sh
set -uo pipefail
# Drawn offscreen only: nothing here reaches a running desktop. Qt's GTK
# platform theme would look for one.
unset WAYLAND_DISPLAY HYPRLAND_INSTANCE_SIGNATURE DISPLAY QT_QPA_PLATFORMTHEME
repo=$(cd "$(dirname "$0")/.." && pwd)
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT

failures=0
check() {
  local name=$1 got=$2 want=$3
  if [[ $got == "$want" ]]; then
    echo "PASS $name"
  else
    echo "FAIL $name: got '$got', want '$want'"
    failures=$((failures + 1))
  fi
}

# render <folder> <scene> <shot>...: what the picker asked of its service.
render() {
  local dir=$1 scene=$2
  shift 2
  "$repo/tools/shell-render" --log --wait 1000 --timeout 40 --out "$out/$dir" --payload "{\"scene\":\"$scene\"}" \
    ../tools/shell-render.d/ClipboardGallery.qml "$@" 2>&1 | sed -n 's/.*RENDER \(paste\|copy\|open\|dismissed\)/\1/p'
}

# The middle of a label in a shot's listing, as "x,y" for a click; the
# place of a text that starts with the words, as its "y".
middle() { awk -F'\t' -v text="$2" '$5 == text { printf "%d,%d", $2 + $3 / 2, $1 + 8; exit }' "$out/$1.txt"; }
top_of() { awk -F'\t' -v text="$2" 'index($5, text) == 1 { print $1; exit }' "$out/$1.txt"; }
texts() { cut -f5 "$out/$1.txt"; }

# Where the controls are: the long entry under the cursor.
render look mixed "shown:0x0:Down" >/dev/null
copy=$(middle look/shown "Copy")
open=$(middle look/shown "Open")
clear=$(middle look/shown "Clear all")
preview=$(top_of look/shown "# Notes from the release call / 1.")
if [[ -z $copy || -z $open || -z $clear || -z $preview ]]; then
  echo "FAIL the picker has Clear all, a preview, Copy and Open: got clear '$clear', preview '$preview', copy '$copy', open '$open'"
  exit 1
fi
echo "PASS the picker has Clear all, a preview, Copy and Open"

# Copy and Open: the entry the preview shows, the picker closed first.
got=$(render act mixed "copied:0x0:click=$copy" "opened:0x0:Down click=$open")
check "Copy copies the entry shown and Open opens it, each closing the picker first" "$got" \
  "$(printf '%s\n' dismissed 'copy text:1' dismissed 'open text:2')"

# The preview: the wheel moves a long entry, and the next entry and the one
# gone back to start from the top.
px=${copy%,*}
render scroll mixed "top:0x0:Down" "down:0x0:wheel=$px,300,-360 wait=400" "next:0x0:Down" "back:0x0:Up" >/dev/null
at_top=$(top_of scroll/top "# Notes from the release call / 1.")
scrolled=$(top_of scroll/down "# Notes from the release call / 1.")
check "the preview starts at its top" "$at_top" "$preview"
if [[ -n $scrolled ]] && (( scrolled < at_top - 100 )); then
  echo "PASS the wheel scrolls a long preview"
else
  echo "FAIL the wheel scrolls a long preview: its text is at y '$scrolled', was at '$at_top'"
  failures=$((failures + 1))
fi
check "another entry's preview starts at its top" "$(top_of scroll/next "https://wiki.archlinux.org/title/Clipboard")" "$preview"
check "back on the long entry, its preview starts at its top" "$(top_of scroll/back "# Notes from the release call / 1.")" "$preview"

# Clear all asks first; Cancel leaves the history, Clear all there empties
# what is not pinned, and with only pinned entries left the button is gone.
render clear mixed "asked:0x0:click=$clear" "kept:0x0:Return" "cleared:0x0:click=$clear Right Return" >/dev/null
check "Clear all asks first" "$(texts clear/asked | grep -c '^Clear the clipboard history? Pinned entries stay\.$')" 1
check "Cancel keeps the history" "$(texts clear/kept | grep -c '^karchy update$')" 1
check "Clear all empties what is not pinned" "$(texts clear/cleared | grep -c '^karchy update$')" 0
check "a pinned entry stays" "$(texts clear/cleared | grep -c '^Invoice 2026-118$')" 2
check "nothing left to clear: no Clear all" "$(texts clear/cleared | grep -c '^Clear all$')" 0
render pinned pinned "only:0x0" >/dev/null
check "only pinned entries: no Clear all" "$(texts pinned/only | grep -c '^Clear all$')" 0
render empty empty "none:0x0" >/dev/null
check "an empty history has no Clear all, Copy or Open" "$(texts empty/none | grep -c '^\(Clear all\|Copy\|Open\)$')" 0

if ((failures == 0)); then echo "ALL PASS"; else echo "$failures FAILED"; exit 1; fi
