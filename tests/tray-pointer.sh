#!/bin/bash
# The bar's tray (shell/plugins/bar/widgets/Tray.qml) under the pointer:
#   - a click on its arrow, left or right, opens the card that pins and hides
#     icons, and the same click again closes it
#   - a right click on an icon whose app publishes no menu, as a Windows app
#     under Wine, asks the app to open its own: the real
#     bin/karchy-tray-context-menu finds the item and calls its ContextMenu
#   - a right click on an icon with a D-Bus menu opens that menu in the
#     shell, and the app is asked nothing
# tools/shell-render.d/TrayGallery.qml is the real tray on a strip that
# stands in for the bar, with stand-in apps' icons on a session bus of the
# test's own (RENDER_TRAY): nothing of it reaches this desktop's tray, bus
# or compositor. The pointer's place is 0 0, as there is no compositor to
# ask. Needs quickshell, dbus-daemon and python-gobject; about 15 s.
# Usage: tests/tray-pointer.sh
set -u
root=$(cd "$(dirname "$0")/.." && pwd)
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT

# What the tray opened at each picture. One icon is at 62,37 and the arrow
# beside it at 89,37.
state() {
  sed -E 's/^ +//; s/ +$//' | awk '
    $1 == "manage" || $1 == "icon" { last = $0 }
    $1 == "shot" { print $2 ": " (last == "" ? "nothing open" : last) }
    $1 == "error:" { print }'
}

got=$(RENDER_TRAY="wine-0x200d4-0" "$root/tools/shell-render" --out "$out" --wait 1500 --timeout 90 ../tools/shell-render.d/TrayGallery.qml \
  "start:0x0" \
  "arrow-left:0x0:click=89,37 wait=300" \
  "arrow-left-again:0x0:click=89,37 wait=300" \
  "arrow-right:0x0:right=89,37 wait=300" \
  "arrow-right-again:0x0:right=89,37 wait=300" \
  "wine-right:0x0:right=62,37 wait=2500" 2>&1 | state)
expected="start: nothing open
arrow-left: manage card open
arrow-left-again: manage card closed
arrow-right: manage card open
arrow-right-again: manage card closed
wine-right: manage card closed"
if [[ $got != "$expected" ]]; then
  echo "FAIL the tray's arrow under the pointer:"
  diff <(echo "$expected") <(echo "$got")
  exit 1
fi
asked=$(cat "$out/tray-calls.txt")
if [[ $asked != "wine-0x200d4-0 ContextMenu 0 0" ]]; then
  echo "FAIL a right click on a Wine app's icon asks the app for its menu, once; it was asked:"
  echo "${asked:-nothing}"
  exit 1
fi

got=$(RENDER_TRAY="nm-applet:menu" "$root/tools/shell-render" --out "$out" --wait 1500 --timeout 90 ../tools/shell-render.d/TrayGallery.qml \
  "native-right:0x0:right=62,37 wait=2500" 2>&1 | state)
expected="native-right: icon menu open"
if [[ $got != "$expected" ]]; then
  echo "FAIL a right click on an icon with a D-Bus menu opens it in the shell:"
  diff <(echo "$expected") <(echo "$got")
  exit 1
fi
asked=$(cat "$out/tray-calls.txt")
if [[ -n $asked ]]; then
  echo "FAIL an app that publishes its menu is asked nothing on a right click; it was asked:"
  echo "$asked"
  exit 1
fi

echo "tray-pointer ok"
