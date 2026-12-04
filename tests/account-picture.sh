#!/bin/bash
# An account picture (shell/Ui/AccountPicture.qml, D-290) shows in a window
# that draws it after another already has, as the lock does after Settings ›
# Users: Qt hands the second one the picture it has already read, without the
# imageLoaded signal. tools/shell-render.d/PictureGallery.qml draws both.
# Needs quickshell; about 5 s.
# Usage: tests/account-picture.sh
set -u
root=$(cd "$(dirname "$0")/.." && pwd)
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT

got=$("$root/tools/shell-render" --out "$out" --wait 2000 \
  --payload "{\"picture\":\"$root/addons/project-picker/docs/preview.png\"}" \
  ../tools/shell-render.d/PictureGallery.qml shot:0x0 2>&1 | sed -n 's/^ *pictures //p')
if [[ $got == "true true" ]]; then
  echo "account-picture ok"
else
  echo "FAIL the picture drawn first and the one drawn after it show: '$got', expected 'true true'"
  exit 1
fi
