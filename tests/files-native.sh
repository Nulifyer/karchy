#!/bin/bash
# Karchy.Files (native/files) on real files, headless: see
# tests/files-native/checks.qml for what it checks. Builds the module into
# native/files/build when it isn't built yet; needs cmake, Qt 6 and qml6.
# The files live under out/ (the Trash needs a real disk, not tmpfs).
# Usage: tests/files-native.sh
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
build=$repo/native/files/build
if [[ ! -f $build/qml/Karchy/Files/qmldir ]]; then
  cmake -S "$repo/native/files" -B "$build" -DCMAKE_BUILD_TYPE=Release >/dev/null
fi
cmake --build "$build" -j"$(nproc)" >/dev/null

mkdir -p "$repo/out"
t=$(mktemp -d "$repo/out/files-native.XXXXXX")
trap 'rm -rf "$t"' EXIT
mkdir -p "$t/A/Photos" "$t/B/Photos" "$t/X" "$t/Y" "$t/Real/sub" "$t/Templates" "$t/data/Trash/files" "$t/data/Trash/info"
echo new > "$t/A/Photos/a.txt"
echo old > "$t/B/Photos/old.txt"
echo x > "$t/X/notes.txt"
echo y > "$t/Y/notes.txt"
echo deep > "$t/Real/sub/deep.txt"
echo "# Note" > "$t/Templates/Note.md"
ln -s Real "$t/Link"
# What Empty Trash must take too: a file with no info, an info with no file.
echo orphan > "$t/data/Trash/files/lost.bin"
printf '[Trash Info]\nPath=/nowhere\nDeletionDate=2026-01-01T00:00:00\n' > "$t/data/Trash/info/gone.trashinfo"

out=$(XDG_DATA_HOME="$t/data" QT_FORCE_STDERR_LOGGING=1 QT_QPA_PLATFORM=offscreen QML_IMPORT_PATH="$build/qml" \
  timeout 60 qml6 "$repo/tests/files-native/checks.qml" -- "$t" 2>&1 | grep -E "PASS|FAIL|TIMEOUT" | sed 's/^qml: //')
echo "$out"
[[ $out == *"ALL PASS"* ]]

# FilePicker, the shell's side of Files as other apps' dialog (D-207), on a
# private session bus: picker.qml holds it, picker-call.py calls it as
# karchy-files-portal does.
# shellcheck disable=SC2016 # $1 is the inner shell's
picker=$(QT_FORCE_STDERR_LOGGING=1 QT_QPA_PLATFORM=offscreen QML_IMPORT_PATH="$build/qml" timeout 60 \
  dbus-run-session -- bash -c 'qml6 "$1/tests/files-native/picker.qml" >/dev/null 2>&1 & python3 "$1/tests/files-native/picker-call.py"' \
  _ "$repo" 2>&1 | grep -E "PASS|FAIL")
echo "$picker"
[[ $picker == *"ALL PASS"* ]]

# karchy-file-chooser, the GTK 3 module (D-209): real GtkFileChooserDialogs
# against a stand-in FilePicker on a private session bus, drawn by GTK's
# broadway backend (no screen needed).
log="$t/gtk3.log"
# shellcheck disable=SC2016 # $1 and $2 are the inner shell's
gtk3=$(timeout 120 dbus-run-session -- bash -c '
  broadwayd :47 >/dev/null 2>&1 & bp=$!
  sleep 0.5
  GDK_BACKEND=broadway BROADWAY_DISPLAY=:47 GTK3_MODULES="$1/gtk-3.0/modules/libkarchy-file-chooser.so" \
    python3 -u "$2/tests/files-native/gtk3-dialogs.py" "$2/tests/files-native/gtk3-picker-stub.py" "$3"
  kill "$bp"' _ "$build" "$repo" "$log" 2>&1 | grep -E "PASS|FAIL")
echo "$gtk3"
[[ $gtk3 == *"ALL PASS"* ]]
