#!/bin/bash
# The menu (shell/plugins/menu/Menu.qml) under the pointer: a click into a
# submenu leaves the cursor on the row then under the pointer, with no hover
# before or after (an absolute pointer: a VM's tablet, a remote desktop, a
# pen), so Enter applies the row pointed at.
# tools/shell-render.d/MenuGallery.qml is the real menu with made-up apps, in
# a window that stands in for the screen. It starts nothing: a row's action
# is printed, which the last step checks, and tools/shell-render keeps the
# commands that open a terminal or an app from this desktop. Needs
# quickshell; about 10 s.
# Usage: tests/menu-pointer.sh
set -u
root=$(cd "$(dirname "$0")/.." && pwd)
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
mkdir "$out/home"

# Where the menu is and the row its cursor is on at each picture. The root's
# rows are 53 px apart from y 213, and a submenu's card keeps the root's top
# edge: the click on Packages, the second row, leaves the pointer on the
# submenu's second row, Install package.
state() {
  sed -E 's/^ +//; s/ +$//' | awk '
    $1 == "menu" { last = $2 " " $4 }
    $1 == "action" { $1 = "printed, not run:"; print }
    $1 == "not" { print }
    $1 == "shot" { print $2 ": " last }
    $1 == "error:" { print }'
}

got=$("$root/tools/shell-render" --home "$out/home" --out "$out" --wait 1500 --timeout 90 ../tools/shell-render.d/MenuGallery.qml \
  "click-into:0x0:click=640,290" \
  "action:0x0:click=640,290" 2>&1 | state)
# The click on Install package closes the menu, as a chosen row does, so the
# last picture has no window to draw.
expected="click-into: packages packages.install
printed, not run: xdg-terminal-exec --app-id=org.karchy.terminal karchy-pkg-install
error: the window was closed before shot action"
if [[ $got != "$expected" ]]; then
  echo "FAIL the menu's submenus under the pointer:"
  diff <(echo "$expected") <(echo "$got")
  exit 1
fi
echo "menu-pointer ok"
