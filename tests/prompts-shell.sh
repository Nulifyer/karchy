#!/bin/bash
# An app's message dialog through the whole chain (D-245): a GTK 3 dialog
# shaped like VS Code's close prompt, karchy-message-dialog in the app, the
# shell's real prompt service (shell/plugins/prompts) drawn offscreen by
# tools/shell-render, and keys pressed in the shell's window. Checks what
# the app gets back: Enter on the default button, Tab to another button and
# Space, the check box ticked and Escape. GTK's own dialog must never show.
# Needs quickshell, broadwayd, cmake and GTK 3; about 15 s a case.
# Usage: tests/prompts-shell.sh
set -uo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
build=$repo/native/files/build
if [[ ! -f $build/CMakeCache.txt ]]; then
  cmake -S "$repo/native/files" -B "$build" -DCMAKE_BUILD_TYPE=Release >/dev/null
fi
cmake --build "$build" -j"$(nproc)" --target karchy-message-dialog >/dev/null 2>&1 || exit 1

# A socket's path has room for 107 bytes: a short folder in the runtime dir.
run=$(mktemp -d "${XDG_RUNTIME_DIR:-/tmp}/kp.XXXXXX")
out=$(mktemp -d)
trap 'rm -rf "$run" "$out"' EXIT

client=$(mktemp "$out/client.XXXXXX.py")
cat >"$client" <<'EOF'
import gi
gi.require_version("Gtk", "3.0")
from gi.repository import Gtk
d = Gtk.MessageDialog(modal=True, message_type=Gtk.MessageType.WARNING, buttons=Gtk.ButtonsType.NONE,
                      text="Do you want to save the changes you made to notes.md?")
d.format_secondary_text("Your changes will be lost if you don't save them.")
d.set_title("Visual Studio Code")
check = Gtk.CheckButton(label="Don't ask again")
d.get_message_area().add(check)
check.show()
d.add_button("_Save", 0)
d.add_button("Do_n't Save", 1)
d.add_button("_Cancel", 2)
d.set_default_response(0)
mapped = []
d.connect("map", lambda w: mapped.append(1))
r = d.run()
print("RESULT %d %s %s" % (r, check.get_active(), bool(mapped)), flush=True)
EOF

failures=0
# case <name> <steps> <expected "response checked gtk-shown">
case_() {
  local name=$1 steps=$2 want=$3 got
  XDG_RUNTIME_DIR=$run broadwayd :51 >/dev/null 2>&1 &
  local bp=$!
  sleep 0.5
  (sleep 1.5; XDG_RUNTIME_DIR=$run GDK_BACKEND=broadway BROADWAY_DISPLAY=:51 \
    GTK3_MODULES="$build/gtk-3.0/modules/libkarchy-message-dialog.so" \
    timeout 30 python3 "$client" >"$out/$name.client" 2>&1) &
  local cp=$!
  # The last step closes the window, so shell-render ends unhappy; what
  # counts is what the app got.
  XDG_RUNTIME_DIR=$run "$repo/tools/shell-render" --wait 4000 --timeout 15 --out "$out/$name" \
    --payload '{}' plugins/prompts/Service.qml "asked:0x0" "answered:0x0:$steps" >"$out/$name.render" 2>&1
  wait "$cp"
  kill "$bp" 2>/dev/null
  wait "$bp" 2>/dev/null
  got=$(sed -n 's/^RESULT //p' "$out/$name.client")
  if [[ $got == "$want" ]]; then
    echo "PASS $name"
  else
    echo "FAIL $name: got '$got', want '$want'"
    sed 's/^/  /' "$out/$name.client" "$out/$name.render" | tail -8
    failures=$((failures + 1))
  fi
}

case_ "enter: the default button" "Return" "0 False False"
case_ "tab, space: another button" "Tab Space" "1 False False"
case_ "the check box, then escape" "Shift+Tab Space Escape" "-4 True False"

if ((failures == 0)); then echo "ALL PASS"; else echo "$failures FAILED"; exit 1; fi
