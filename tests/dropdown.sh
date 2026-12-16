#!/bin/bash
# The dropdowns (shell/Ui/Dropdown.qml, SearchableDropdown.qml) and the slider
# (PanelSlider.qml) under the pointer and the keyboard together:
#   - a click chooses the row clicked, also after the arrow keys moved the
#     cursor off it while the pointer stayed
#   - the arrow keys keep the cursor while the list scrolls under a still
#     pointer
#   - the wheel moves the list and the cursor goes to the row then under the
#     pointer
#   - a sideways wheel over a slider leaves it where it is
# tools/shell-render.d/DropdownGallery.qml has the controls; each list is
# longer than its popup. Needs quickshell; about 10 s.
# Usage: tests/dropdown.sh
set -u
root=$(cd "$(dirname "$0")/.." && pwd)
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT

# Plain, then searchable: the pointer rests on a row (two moves, the second
# the one that counts as moving), the keys move the cursor on, and then either
# a click without a move chooses the row under the pointer ("Option 3" both
# times), or Return chooses the row the keys reached, past the end of what the
# popup showed ("Option 11", "Option 13"), or the wheel turns one notch back
# and Return chooses the row that came under the pointer ("Option 3",
# "Option 9"). Then the slider at 50, step 10: a wheel event with no up or down
# in it, and one notch up.
got=$("$root/tools/shell-render" --out "$out" --wait 1200 ../tools/shell-render.d/DropdownGallery.qml \
  "clicked:0x0:click=120,36 move=120,131 move=123,133 Down Down click=123,133" \
  "keys:0x0:click=120,36 move=120,259 move=123,261 Down Down Down Down wait=300 Return" \
  "wheel:0x0:click=120,36 move=120,131 move=123,133 wheel=123,133,120 wait=500 Return" \
  "sclicked:0x0:click=400,36 wait=200 move=400,180 move=403,182 Down Down Down click=403,182" \
  "skeys:0x0:click=400,36 wait=200 move=400,270 move=403,272 Down Down Down Down Down Down Down Down wait=300 Return" \
  "swheel:0x0:click=400,36 wait=200 move=400,180 move=403,182 wheel=403,182,120 wait=500 Return" \
  "slider:0x0:wheel=120,450,0 wheel=120,450,120" 2>&1 | sed -n 's/^ *\(chose\|slider\) /\1 /p' | sed 's/ *$//')
expected="chose plain n3
chose plain n11
chose plain n3
chose searchable n3
chose searchable n13
chose searchable n9
slider 60"
if [[ $got == "$expected" ]]; then
  echo "dropdown ok"
else
  echo "FAIL the dropdowns and the slider:"
  diff <(echo "$expected") <(echo "$got")
  exit 1
fi
