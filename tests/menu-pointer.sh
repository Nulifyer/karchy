#!/bin/bash
# The menu (shell/plugins/menu/Menu.qml) under the pointer:
#   - a click into a submenu leaves the cursor on the row then under the
#     pointer, with no hover before or after (an absolute pointer: a VM's
#     tablet, a remote desktop, a pen), so Enter applies the row pointed at
#   - the Back button beside a submenu's name goes back a level, and so does
#     the mouse's back button over a row, over the search line and outside
#     the card; the cursor is then on the submenu just left
#   - an app's row has an Uninstall button under the cursor: it asks first,
#     the mouse's back button does nothing while it asks, Cancel keeps the
#     app and Uninstall removes it
# tools/shell-render.d/MenuGallery.qml is the real menu with made-up apps, in
# a window that stands in for the screen. It starts nothing: a row's action
# is printed, which the last step of the first run checks, and
# tools/shell-render keeps the commands that open a terminal or an app from
# this desktop. Needs quickshell; about 25 s.
# Usage: tests/menu-pointer.sh
set -u
root=$(cd "$(dirname "$0")/.." && pwd)
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
mkdir "$out/home"

# Where the menu is and the row its cursor is on at each picture, and each
# app removed. The root's rows are 53 px apart from y 213; a submenu's card
# keeps the root's top edge, so its Back button is at 476,189.
state() {
  sed -E 's/^ +//; s/ +$//' | awk '
    $1 == "menu" { last = $2 " " $4 }
    $1 == "remove" { print "removed " $2 }
    $1 == "action" { $1 = "printed, not run:"; print }
    $1 == "not" { print }
    $1 == "shot" { print $2 ": " last }
    $1 == "error:" { print }'
}

got=$("$root/tools/shell-render" --home "$out/home" --out "$out" --wait 1500 --timeout 90 ../tools/shell-render.d/MenuGallery.qml \
  "click-into:0x0:click=640,290" \
  "back-button:0x0:click=476,189" \
  "back-over-row:0x0:Return back=640,450" \
  "back-outside:0x0:Return back=100,100" \
  "back-over-line:0x0:Return back=600,189" \
  "action:0x0:Return click=640,290" 2>&1 | state)
# The click on Install package closes the menu, as a chosen row does, so the
# last picture has no window to draw.
expected="click-into: packages packages.install
back-button: root packages
back-over-row: root packages
back-outside: root packages
back-over-line: root packages
printed, not run: xdg-terminal-exec --app-id=org.karchy.terminal karchy-pkg-install
error: the window was closed before shot action"
if [[ $got != "$expected" ]]; then
  echo "FAIL the menu's submenus under the pointer:"
  diff <(echo "$expected") <(echo "$got")
  exit 1
fi

# Opened in Apps, whose card is 106 px lower. The pointer goes to the third
# app, Task manager, and clicks the button at the row's end.
got=$("$root/tools/shell-render" --home "$out/home" --out "$out" --wait 1500 --timeout 90 --payload '{"menu":"apps"}' ../tools/shell-render.d/MenuGallery.qml \
  "ask:0x0:move=700,449 move=702,450 click=810,450" \
  "back-while-asking:0x0:back=640,343" \
  "cancel:0x0:Return" \
  "uninstall:0x0:click=810,450 Tab Return wait=300" 2>&1 | state)
expected="ask: apps apps.org.karchy.task-manager
back-while-asking: apps apps.org.karchy.task-manager
cancel: apps apps.org.karchy.task-manager
removed org.karchy.task-manager
uninstall: apps apps.org.karchy.task-manager"
if [[ $got != "$expected" ]]; then
  echo "FAIL the menu's Uninstall button:"
  diff <(echo "$expected") <(echo "$got")
  exit 1
fi
if ! grep -q 'Do you want to uninstall Task manager?' "$out/ask.txt" "$out/back-while-asking.txt" \
  || grep -q 'Do you want to uninstall' "$out/cancel.txt" || grep -q 'Task manager' "$out/uninstall.txt"; then
  echo "FAIL the menu's Uninstall button: the question is asked until it is answered, and the app is gone after Uninstall"
  exit 1
fi
echo "menu-pointer ok"
