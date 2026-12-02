#!/bin/bash
# karchy-message-dialog, the GTK 3 module (D-245): real GtkMessageDialogs
# against a stand-in prompt service, drawn by GTK's broadway backend (no
# screen needed). See tests/prompts/gtk3-messages.py for what it checks.
# Builds native/files into native/files/build when needed; needs cmake,
# GTK 3 and broadwayd.
# Usage: tests/prompts-gtk3.sh
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
build=$repo/native/files/build
if [[ ! -f $build/CMakeCache.txt ]]; then
  cmake -S "$repo/native/files" -B "$build" -DCMAKE_BUILD_TYPE=Release >/dev/null
fi
cmake --build "$build" -j"$(nproc)" --target karchy-message-dialog >/dev/null 2>&1

run=$(mktemp -d)
trap 'rm -rf "$run"' EXIT
# shellcheck disable=SC2016 # $1 and $2 are the inner shell's
out=$(XDG_RUNTIME_DIR=$run timeout 120 bash -c '
  broadwayd :48 >/dev/null 2>&1 & bp=$!
  sleep 0.5
  GDK_BACKEND=broadway BROADWAY_DISPLAY=:48 GTK3_MODULES="$1/gtk-3.0/modules/libkarchy-message-dialog.so" \
    python3 -u "$2/tests/prompts/gtk3-messages.py"
  kill "$bp"' _ "$build" "$repo" 2>&1 | grep -E "PASS|FAIL")
echo "$out"
[[ $out == *"ALL PASS"* ]]
