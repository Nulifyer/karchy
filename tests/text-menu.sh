#!/bin/bash
# The right-click menu of text fields (shell/Ui/TextMenu.qml): the right
# button, the menu key and Shift+F10 open it, its entries edit the field, an
# Escape closes it and not what is behind it, the keyboard stays in the field
# all along (Files' rename and the address bar save or close when it leaves
# them), and a right-click on what is selected keeps it selected.
# tools/shell-render.d/TextMenuGallery.qml has the fields.
# Needs quickshell; about 10 s.
# Usage: tests/text-menu.sh
set -u
root=$(cd "$(dirname "$0")/.." && pwd)
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT

# Cut by the menu key; pasted twice by the right button and Shift+F10; Escape
# closes the menu, then reaches the field; a password is never cut or copied,
# so its first entry is Paste.
got=$("$root/tools/shell-render" --out "$out" --wait 1500 ../tools/shell-render.d/TextMenuGallery.qml \
  "cut:0x0:click=60,35 text=ab Ctrl+a Menu Return" \
  "paste:0x0:right=60,35 Down Return Shift+F10 Return" \
  "escape:0x0:Menu Escape Escape" \
  "password:0x0:click=60,85 text=pw Ctrl+a Menu Return" \
  "read:0x0:right=60,178 Down Return" 2>&1 | sed -n 's/^ *\(text\|left\|escape\|selected\) /\1 /p' | sed 's/ *$//')
expected="text name a
text name ab
text name
text name ab
text name abab
escape name
left name
text password p
text password pw
text password ab
selected Text that can only be selected"
if [[ $got != "$expected" ]]; then
  echo "FAIL the text menu:"
  diff <(echo "$expected") <(echo "$got")
  exit 1
fi

# The right button on the last half of the last selected character keeps the
# selection, so Cut is there: a field too long for its box, all selected, is
# shown at its end, against the field's right edge.
wide=$(printf 'W%.0s' {1..30})
last=$("$root/tools/shell-render" --out "$out" --wait 1500 ../tools/shell-render.d/TextMenuGallery.qml \
  "edge:0x0:click=60,35 text=$wide Ctrl+a right=247,35 Down Return" 2>&1 | sed -n 's/^ *text name *//p' | tail -1)
if [[ -n $last ]]; then
  echo "FAIL the text menu: a right-click on the end of the selection dropped it (the field holds '$last')"
  exit 1
fi
echo "text-menu ok"
