#!/bin/bash
# The audio panel names the port an output plays through: a sound card that
# is speakers or headphones under one name ("Analog Stereo") is "Speakers
# (Analog Stereo)" or "Headphones (Analog Stereo)", at the top of the panel
# and in the list of outputs; an output with one port keeps its name. Drawn
# offscreen by tools/shell-render on its stand-in PipeWire (RENDER_PIPEWIRE)
# and the pactl that gives its ports, so this computer's sound is not read
# or changed. The names and icons themselves: tests/audio-ports.js.
# Needs quickshell and pipewire; about 15 s.
# Usage: tests/audio-panel-ports.sh
set -u
root=$(cd "$(dirname "$0")/.." && pwd)
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT

fail=0
for port in speakers headphones; do
  RENDER_PIPEWIRE=$port "$root/tools/shell-render" --out "$out" --ui "$root/tools/shell-render.d/panel" \
    --payload '{"panel":"audio","open":true}' ../tools/shell-render.d/PanelGallery.qml "$port:380x640" >/dev/null 2>&1
  names=$(cut -f5 "$out/$port.txt" 2>/dev/null)
  name="${port^} (Analog Stereo)"
  # At the top, and the output's row.
  if (( $(grep -cxF "$name" <<<"$names") != 2 )); then
    echo "FAIL $port: \"$name\" is not shown twice:"
    echo "$names"
    fail=1
  fi
  grep -qxF "Digital Stereo (HDMI)" <<<"$names" || { echo "FAIL $port: an output with one port has another name"; fail=1; }
  grep -qxF "Jabra Evolve2 65" <<<"$names" || { echo "FAIL $port: the USB headset has another name"; fail=1; }
  # The microphone of the same card has no port in its name.
  grep -qxF "Analog Stereo" <<<"$names" || { echo "FAIL $port: the input's name changed"; fail=1; }
done

(( fail )) && exit 1
echo "audio-panel-ports ok"
