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
mkdir "$t/Select"
touch "$t/Select"/{1..9}.txt
mkdir "$t/ReadOnly"
chmod 555 "$t/ReadOnly"
mkdir "$t/Closed"
chmod 000 "$t/Closed"
# What Empty Trash must take too: a file with no info, an info with no file.
echo orphan > "$t/data/Trash/files/lost.bin"
printf '[Trash Info]\nPath=/nowhere\nDeletionDate=2026-01-01T00:00:00\n' > "$t/data/Trash/info/gone.trashinfo"

out=$(XDG_DATA_HOME="$t/data" QT_FORCE_STDERR_LOGGING=1 QT_QPA_PLATFORM=offscreen QML_IMPORT_PATH="$build/qml" \
  timeout 60 qml6 "$repo/tests/files-native/checks.qml" -- "$t" 2>&1 | grep -E "PASS|FAIL|TIMEOUT" | sed 's/^qml: //')
echo "$out"
[[ $out == *"ALL PASS"* ]]

# The Trash on drives (tests/files-native/trash-drive.qml). The drives are
# folders here bind-mounted on themselves in a mount namespace of this
# person's own, so they are volumes in the mount table without root or a
# loop device: "good" with a .Trash-$uid whose records name a comma, a ;, a
# backslash, an escaped name, an absolute path, a ".." and a link off the
# drive, and a sticky .Trash; "bad" with .Trash-$uid a link to a folder
# outside and a .Trash without the sticky bit. Nothing outside "good" may
# change.
d="$t/drives"
uid=$(id -u)
mkdir -p "$d/good/docs" "$d/good/.Trash-$uid"/{files,info} "$d/good/.Trash/$uid"/{files,info} \
  "$d/bad/.Trash/$uid"/{files,info} "$d/outside/trash"/{files,info} "$d/home"
chmod 1777 "$d/good/.Trash"
chmod 777 "$d/bad/.Trash"
ln -s ../outside/trash "$d/bad/.Trash-$uid"
ln -s ../outside "$d/good/link"
trashed() {  # trash folder, name in it, its Path=
  echo "$2" >"$1/files/$2"
  printf '[Trash Info]\nPath=%s\nDeletionDate=2026-01-01T00:00:00\n' "$3" >"$1/info/$2.trashinfo"
}
g="$d/good/.Trash-$uid"
trashed "$g" 'a,b.txt' 'docs/a,b.txt'
trashed "$g" 'x;y.txt' 'docs/x;y.txt'
trashed "$g" 'back\slash.txt' 'docs/back\slash.txt'
trashed "$g" escaped.txt 'docs/caf%C3%A9%20menu%25.txt'
trashed "$g" abs.txt "$d/outside/abs.txt"
trashed "$g" up.txt '../outside/up.txt'
trashed "$g" via.txt 'link/via.txt'
trashed "$d/good/.Trash/$uid" shared.txt shared.txt
trashed "$d/outside/trash" victim.txt victim.txt
trashed "$d/bad/.Trash/$uid" unsticky.txt unsticky.txt
untouched() { (cd "$d" && find outside bad -printf '%p %y %s\n' | sort); }
before=$(untouched)
if unshare -rm true 2>/dev/null; then
  # shellcheck disable=SC2016 # $1 to $4 are the inner shell's
  drive=$(XDG_DATA_HOME="$d/home" QT_FORCE_STDERR_LOGGING=1 QT_QPA_PLATFORM=offscreen QML_IMPORT_PATH="$build/qml" \
    timeout 60 unshare -rm bash -c 'mount --bind "$1/good" "$1/good" && mount --bind "$1/bad" "$1/bad" &&
      exec unshare --user --map-user="$2" --map-group="$3" qml6 "$4" -- "$1"' \
    _ "$d" "$uid" "$(id -g)" "$repo/tests/files-native/trash-drive.qml" 2>&1 | grep -E "PASS|FAIL|TIMEOUT" | sed 's/^qml: //')
  if [[ $(untouched) == "$before" ]]; then drive+=$'\nPASS nothing outside the good drive was made or deleted'
  else drive+=$'\nFAIL nothing outside the good drive was made or deleted'; fi
  echo "$drive"
  [[ $drive == *"ALL PASS"* && $drive != *"FAIL"* ]]
else
  echo "skip the Trash on drives: this kernel gives no user namespaces"
fi

# Archives (D-208): tests/files-native/archives.qml on archives made here.
a="$t/archives"
mkdir -p "$a/Z/sub" "$a/out" "$a/into/Z/sub" "$a/src"
printf 'a-new\n' >"$a/Z/a.txt"
printf 'b-new\n' >"$a/Z/sub/b.txt"
printf 'h\n' >"$a/Z/.hidden"
printf 'old-a\n' >"$a/into/Z/a.txt"
printf 'old-b\n' >"$a/into/Z/sub/b.txt"
printf 'old-h\n' >"$a/into/Z/.hidden"
printf '1\n' >"$a/src/one.txt"
printf '2\n' >"$a/src/two.txt"
printf 'private\n' >"$a/src/private.txt"
bsdtar -czf "$a/many.tar.gz" -C "$a/src" one.txt two.txt
bsdtar --format zip --options zip:encryption=zipcrypt --passphrase pw-123 -cf "$a/secret.zip" -C "$a/src" private.txt
python3 -c 'import sys, zipfile
with zipfile.ZipFile(sys.argv[1], "w") as z:
    z.writestr("fine.txt", "fine\n")
    z.writestr("../escaped.txt", "out\n")' "$a/evil.zip"
head -c 60 "$a/secret.zip" >"$a/broken.zip"
arch=$(XDG_DATA_HOME="$t/data" QT_FORCE_STDERR_LOGGING=1 QT_QPA_PLATFORM=offscreen QML_IMPORT_PATH="$build/qml" \
  timeout 90 qml6 "$repo/tests/files-native/archives.qml" -- "$a" 2>&1 | grep -E "PASS|FAIL|TIMEOUT" | sed 's/^qml: //')
# What Extract All did to the names already taken: a.txt replaced, b.txt
# skipped (its old content), .hidden kept beside the new one.
check_content() {
  if [[ $(cat "$1" 2>/dev/null) == "$2" ]]; then arch+=$'\n'"PASS $3"; else arch+=$'\n'"FAIL $3"; fi
}
check_content "$a/into/Z/a.txt" "a-new" "extract all: replaced has the archive's content"
check_content "$a/into/Z/sub/b.txt" "old-b" "extract all: skipped kept its own"
check_content "$a/into/Z/.hidden" "old-h" "extract all: kept both, the old one stays"
check_content "$a/into/Z/.hidden (2)" "h" "extract all: kept both, the new one numbered"
echo "$arch"
[[ $arch == *"ALL PASS"* && $arch != *"FAIL"* ]]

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
