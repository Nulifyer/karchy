#!/bin/bash
# The dropdowns (shell/Ui/Dropdown.qml, SearchableDropdown.qml) under the
# pointer and the keyboard together: a click chooses the row clicked, also
# after the arrow keys moved the cursor off it while the pointer stayed.
# tools/shell-render.d/DropdownGallery.qml has the controls; each list is
# longer than its popup. Needs quickshell; about 10 s.
# Usage: tests/dropdown.sh
set -u
root=$(cd "$(dirname "$0")/.." && pwd)
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT

# Plain, then searchable: the pointer rests on a row, the keys move the cursor
# on, and a click without a move chooses the row under the pointer
# ("Option 3" both times).
got=$("$root/tools/shell-render" --out "$out" --wait 1200 ../tools/shell-render.d/DropdownGallery.qml \
  "clicked:0x0:click=120,36 move=120,131 move=123,133 Down Down click=123,133" \
  "sclicked:0x0:click=400,36 wait=200 move=400,180 move=403,182 Down Down Down click=403,182" 2>&1 | sed -n 's/^ *\(chose\) /\1 /p' | sed 's/ *$//')
expected="chose plain n3
chose searchable n3"
if [[ $got == "$expected" ]]; then
  echo "dropdown ok"
else
  echo "FAIL the dropdowns:"
  diff <(echo "$expected") <(echo "$got")
  exit 1
fi
