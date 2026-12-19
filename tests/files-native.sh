#!/bin/bash
# Karchy.Files (native/files) on real files, headless: see
# tests/files-native/checks.qml for what it checks. Builds the module into
# native/files/build when it isn't built yet; needs cmake, Qt 6 and qml6.
# The files live under out/ (the Trash needs a real disk, not tmpfs).
# Usage: tests/files-native.sh
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
# karchy's session asks Qt for GTK's theme, which needs a display: these run
# offscreen, also with no display at all.
unset QT_QPA_PLATFORMTHEME
build=$repo/native/files/build
if [[ ! -f $build/qml/Karchy/Files/qmldir ]]; then
  cmake -S "$repo/native/files" -B "$build" -DCMAKE_BUILD_TYPE=Release >/dev/null
fi
cmake --build "$build" -j"$(nproc)" >/dev/null

# What the search box matches and how it ranks, on names alone.
cmake --build "$build" --target files-search-check >/dev/null
words=$("$build/files-search-check")
echo "$words"
[[ $words == *"ALL PASS"* && $words != *"FAIL"* ]]

mkdir -p "$repo/out"
t=$(mktemp -d "$repo/out/files-native.XXXXXX")
trap 'chmod -f 755 "$t/Closed" "$t/usage/closed" || true; rm -rf "$t"' EXIT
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

# Disk usage: tests/files-native/disk-usage.qml on a folder made here, whose
# size is counted on its own with find: every inode once, its blocks. In the
# mount namespace it has another drive in it (a tmpfs), which isn't counted.
u="$t/usage"
mkdir -p "$u/big/sub" "$u/small" "$u/links" "$u/.hidden" "$u/closed" "$u/other" "$u/name with spaces"
head -c 8M /dev/urandom >"$u/big/a.bin"
head -c 4M /dev/urandom >"$u/big/sub/b.bin"
head -c 2M /dev/urandom >"$u/.hidden/c.bin"
head -c 3M /dev/urandom >"$u/name with spaces/d e.bin"
for i in {1..40}; do head -c 16K /dev/urandom >"$u/small/$i.txt"; done
truncate -s 1G "$u/sparse.img"
ln "$u/big/a.bin" "$u/links/a.bin"
ln -s big "$u/link"
chmod 000 "$u/closed"
sync -f "$u"
blocks=$({ find "$u" ! -type d -printf '%i %b\n' 2>/dev/null || true; } | sort -u | awk '{ n += $2 } END { printf "%d", n * 512 }')
# shellcheck disable=SC2016 # $1 to $5 are the inner shell's
run_usage=(bash -c '[[ -z $5 ]] || { mount -t tmpfs none "$1/other" && head -c 5M /dev/zero >"$1/other/elsewhere.bin"; } && exec "${@:6}" qml6 "$2" -- "$3" "$4" "$1"' _ "$u")
if unshare -rm true 2>/dev/null; then
  usage=$(QT_FORCE_STDERR_LOGGING=1 QT_QPA_PLATFORM=offscreen QML_IMPORT_PATH="$build/qml" timeout 60 unshare -rm "${run_usage[@]}" \
    "$repo/tests/files-native/disk-usage.qml" "$blocks" drive mount unshare --user --map-user="$uid" --map-group="$(id -g)" 2>&1 | grep -E "PASS|FAIL|TIMEOUT|rror" | sed 's/^qml: //')
else
  usage=$(QT_FORCE_STDERR_LOGGING=1 QT_QPA_PLATFORM=offscreen QML_IMPORT_PATH="$build/qml" timeout 60 "${run_usage[@]}" \
    "$repo/tests/files-native/disk-usage.qml" "$blocks" alone "" env 2>&1 | grep -E "PASS|FAIL|TIMEOUT|rror" | sed 's/^qml: //')
fi
chmod 755 "$u/closed"
echo "$usage"
[[ $usage == *"ALL PASS"* && $usage != *"FAIL"* ]]

# Search on real folders: tests/files-native/search.qml. In the mount
# namespace other/ is a tmpfs (another drive, left out) and bound/ a bind
# mount from the same drive (searched, as /home is from /).
s="$t/search"
mkdir -p "$s/Docs/Old/a/b/c" "$s/src/a" "$s/lib" "$s/target" "$s/node_modules" "$s/media" "$s/bad-tag" \
  "$s/.hidden-dir" "$s/other" "$s/bound" "$t/bound-source"
touch "$s/notes.txt" "$s/footnotes.md" "$s/Docs/notes-2024.txt" "$s/Docs/Old/a/b/c/notes.txt" \
  "$s/2024 Tax Return.pdf" "$s/Résumé.pdf" "$s/report.pdf" "$s/report.pdf.bak" \
  "$s/src/a/x.cpp" "$s/src/y.cpp" "$s/lib/z.cpp" "$s/target/notes-cache.txt" "$s/node_modules/notes-mod.txt" \
  "$s/media/.nomedia" "$s/media/notes-media.txt" "$s/bad-tag/notes-badtag.txt" "$s/.hidden-dir/notes.txt" \
  "$t/bound-source/notes-bound.txt"
printf 'Signature: 8a477f597d28d172789f06886806bc55\n# a cache\n' >"$s/target/CACHEDIR.TAG"
printf 'Signature: not this one\n' >"$s/bad-tag/CACHEDIR.TAG"
# On btrfs, a subvolume of its own in the folder: another device number,
# the same drive.
flags=alone
if [[ $(stat -f -c %T "$s") == btrfs ]] && command -v btrfs >/dev/null && btrfs subvolume create "$s/subvol" >/dev/null 2>&1; then
  touch "$s/subvol/notes-subvol.txt"
  flags=btrfs
fi
if unshare -rm true 2>/dev/null; then
  # shellcheck disable=SC2016 # $1 to $4 are the inner shell's
  found=$(QT_FORCE_STDERR_LOGGING=1 QT_QPA_PLATFORM=offscreen QML_IMPORT_PATH="$build/qml" timeout 60 unshare -rm bash -c '
    mount -t tmpfs none "$1/other" && touch "$1/other/notes-elsewhere.txt" && mount --bind "$2" "$1/bound" &&
      exec unshare --user --map-user="$3" --map-group="$4" qml6 "$5" -- "$1" "$6,mounts"' \
    _ "$s" "$t/bound-source" "$uid" "$(id -g)" "$repo/tests/files-native/search.qml" "$flags" 2>&1 | grep -E "PASS|FAIL|TIMEOUT|rror" | sed 's/^qml: //')
else
  found=$(QT_FORCE_STDERR_LOGGING=1 QT_QPA_PLATFORM=offscreen QML_IMPORT_PATH="$build/qml" timeout 60 \
    qml6 "$repo/tests/files-native/search.qml" -- "$s" "$flags" 2>&1 | grep -E "PASS|FAIL|TIMEOUT|rror" | sed 's/^qml: //')
fi
echo "$found"
[[ $found == *"ALL PASS"* && $found != *"FAIL"* ]]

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
