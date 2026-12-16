#!/bin/bash
# The shell's palette (shell/Commons/Color.qml) is worked out from the
# colors.toml being read alone: a role a theme leaves out goes back to its
# default and never keeps the color of the theme before, and the explicit
# foreground, background and accent come before their Base16 names wherever
# they stand in the file. tools/shell-render.d/PaletteGallery.qml reads the
# files in order and prints the roles after each.
# Needs quickshell; about 5 s.
# Usage: tests/color-palette.sh
set -u
root=$(cd "$(dirname "$0")/.." && pwd)
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT

# A whole theme; one that names no color at all; one in Base16 names with an
# accent of its own before them.
payload=$(jq -cn '{loads: [
  "foreground = \"#112233\"\nbackground = \"#445566\"\naccent = \"#778899\"\ncolor1 = \"#aa1122\"\nmuted = \"#223344\"\n",
  "mode = \"light\"\n",
  "accent = \"#123456\"\ncolor4 = \"#654321\"\ncolor0 = \"#010203\"\ncolor7 = \"#fefefd\"\ncolor8 = \"#667788\"\n"
]}')
got=$("$root/tools/shell-render" --out "$out" --wait 300 --payload "$payload" ../tools/shell-render.d/PaletteGallery.qml palette:0x0 2>&1 \
  | sed -n 's/^ *palette /palette /p' | sed 's/ *$//')
# foreground background accent urgent muted
expected="palette #112233 #445566 #778899 #aa1122 #223344
palette #cacccc #101315 #cacccc #a55555 #cacccc
palette #fefefd #010203 #123456 #a55555 #667788"
if [[ $got == "$expected" ]]; then
  echo "color-palette ok"
else
  echo "FAIL the palette:"
  diff <(echo "$expected") <(echo "$got")
  exit 1
fi
