#!/bin/bash
# What a screen reader is told of the bar's buttons (shell/Ui/WidgetButton.qml):
# a label is its name and its tooltip describes it; an icon's name is the
# first line of its tooltip, and it keeps that name while the tooltip is
# empty; accessibleName names an icon that has no tooltip; an icon with
# neither is left out. tools/shell-render.d/BarNamesGallery.qml has the
# buttons. Needs quickshell; about 5 s.
# Usage: tests/bar-names.sh
set -u
root=$(cd "$(dirname "$0")/.." && pwd)
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT

got=$("$root/tools/shell-render" --out "$out" --wait 1500 \
  ../tools/shell-render.d/BarNamesGallery.qml shot:0x0 2>&1 | sed -n 's/^ *name //p' | sed 's/ *$//')
expected="label 12:43|Wednesday, 16 December|false
icon 4 containers running|Podman|false
emptied Clipboard||false
named Menu||false
nameless ||true"
if [[ $got == "$expected" ]]; then
  echo "bar-names ok"
else
  echo "FAIL the names of the bar's buttons:"
  diff <(echo "$expected") <(echo "$got")
  exit 1
fi
