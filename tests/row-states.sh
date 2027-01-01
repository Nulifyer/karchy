#!/bin/bash
# The states of a row in a window's list (shell/Ui/RowHighlight.qml, and
# FocusRing's `walked`), alone and together:
#   - a list that gets the keyboard shows the ring, with nothing selected
#   - a click selects without the ring, also where the list had the keyboard
#   - the next key brings the ring back, on a row that keeps its other states
#   - the keyboard can stand on a row that isn't the selected one
# tools/shell-render.d/RowStatesGallery.qml has the list. Needs quickshell;
# about 5 s.
# Usage: tests/row-states.sh
set -u
root=$(cd "$(dirname "$0")/.." && pwd)
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT

# The rows are 40 high from y 20. Each shot goes on from the last one.
got=$("$root/tools/shell-render" --out "$out" --wait 1200 ../tools/shell-render.d/RowStatesGallery.qml \
  "opened:0x0:move=5,5 p" \
  "clicked:0x0:move=120,80 move=123,82 click=123,82 p" \
  "up:0x0:Up Down p" \
  "down:0x0:Down p" \
  "walked:0x0:n p" \
  "moved:0x0:move=123,121 move=126,123 p" 2>&1 | sed -n 's/^ *row /row /p' | sed 's/ *$//')
expected="row 1 ring
row 2 selected+hovered
row 2 selected+hovered+ring
row 2 hovered
row 3 selected+ring
row 2 hovered
row 3 selected
row 4 ring
row 3 selected+hovered"
if [[ $got == "$expected" ]]; then
  echo "row states ok"
else
  echo "FAIL the states of a list's rows:"
  diff <(echo "$expected") <(echo "$got")
  exit 1
fi
