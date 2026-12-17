#!/bin/bash
# The Wi-Fi password prompt of the network panel: a click on a network that
# needs a password opens it with the keyboard in the field, Cancel closes it
# and forgets what was typed, and so does Escape. Drawn offscreen by
# tools/shell-render on its stand-in NetworkManager (RENDER_NM=1), so no
# network of this computer is searched for, joined or changed.
# Needs quickshell; about 10 s.
# Usage: tests/network-panel-prompt.sh
set -u
root=$(cd "$(dirname "$0")/.." && pwd)
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT

# The first network's row is at y 102; its prompt's Connect is at x 313 and
# Cancel at x 342, both at y 136.
got=$(RENDER_NM=1 "$root/tools/shell-render" --out "$out" --ui "$root/tools/shell-render.d/panel" \
  --payload '{"panel":"network","open":true}' ../tools/shell-render.d/PanelGallery.qml \
  "list:380x560" \
  "open:380x560:click=190,102" \
  "typed:380x560:text=correct-horse" \
  "cancelled:380x560:click=342,136" \
  "again:380x560:click=190,102" \
  "escape:380x560:text=pw Escape" 2>&1 | sed -n 's/^ *shot \([a-z]*\) [0-9x]* focus: /\1 /p')
expected='list PanelKeyCatcher
open PromptField "Password"
typed PromptField "correct-horse"
cancelled PanelKeyCatcher
again PromptField "Password"
escape PanelKeyCatcher'

fail=0
if [[ $got != "$expected" ]]; then
  echo "FAIL the prompt's keyboard focus, shot by shot:"
  diff <(echo "$expected") <(echo "$got")
  fail=1
fi

# The row under the first network: pushed down by the open prompt, back in
# its place once the prompt is cancelled.
row_y() { awk -F'\t' '$NF == "Northwind Staff" { print $1 }' "$out/$1.txt" 2>/dev/null; }
closed=$(row_y list)
for shot in open typed again; do
  [[ -n $closed && $(row_y "$shot") -gt $closed ]] || { echo "FAIL $shot: the prompt is not open under the first network"; fail=1; }
done
for shot in cancelled escape; do
  [[ -n $closed && $(row_y "$shot") == "$closed" ]] || { echo "FAIL $shot: the prompt is still open"; fail=1; }
done

(( fail )) && exit 1
echo "network-panel-prompt ok"
