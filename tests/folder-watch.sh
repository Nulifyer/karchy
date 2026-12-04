#!/bin/bash
# Ui/FolderWatch (D-323): the shell hears of files changing in a folder from
# inotify, without polling, for the Settings pages that follow commands
# (Users, Appearance). Runs the component in an offscreen Quickshell against
# folders of its own and counts its `changed` signals.
#
#   tests/folder-watch.sh
set -euo pipefail

repo=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'kill "$shell" 2>/dev/null || true; rm -rf "$work"' EXIT
failures=0

for needed in quickshell inotifywait; do
  command -v "$needed" >/dev/null || { echo "folder-watch: $needed is missing"; exit 1; }
done

etc=$work/etc
icons=$work/var/lib/AccountsService/icons
mkdir -p "$etc" "$work/var/lib" "$work/config"
cp "$repo/shell/Ui/FolderWatch.qml" "$work/config/"
cat >"$work/config/shell.qml" <<QML
import QtQuick
import Quickshell

ShellRoot {
  FolderWatch {
    folders: ["$icons", "$etc"]
    names: ({ "$etc": ["passwd", "group"] })
    onChanged: console.warn("CHANGED")
  }
}
QML

QT_QPA_PLATFORM=offscreen QT_FORCE_STDERR_LOGGING=1 quickshell -p "$work/config" >"$work/log" 2>&1 &
shell=$!
sleep 1.5

heard() { grep -c CHANGED "$work/log" || true; }
expect() {
  local what=$1 want=$2 got
  sleep 0.6
  got=$(heard)
  if [[ $got == "$want" ]]; then
    echo "ok   $what"
  else
    echo "FAIL $what: $got changes heard, wanted $want"
    failures=$((failures + 1))
  fi
}

# A file renamed into place, as shadow writes /etc/passwd.
echo "root:x:0:0::/root:/bin/bash" >"$etc/passwd+"
mv "$etc/passwd+" "$etc/passwd"
expect "/etc/passwd renamed into place" 1
echo x >"$etc/hostname"
expect "another file in /etc is nothing" 1
echo g >>"$etc/group"
expect "/etc/group written" 2

# The pictures' folder isn't there: watched from /var/lib until it is made,
# and then itself.
mkdir -p "$icons"
expect "the missing folder made" 3
sleep 0.5
printf 'png' >"$icons/.ada.XXXXXX"
expect "a hidden file being written is nothing" 3
mv "$icons/.ada.XXXXXX" "$icons/ada"
expect "a picture renamed into place" 4
rm "$icons/ada"
expect "a picture removed" 5

# A burst is heard once.
for name in a b c d; do echo "$name" >"$icons/$name"; done
expect "four pictures at once, one change" 6

# The pictures' folder deleted and made again: heard once each, and watched
# again once it is back, a picture written at once included.
rm -rf "$icons"
expect "the folder deleted, with its pictures, one change" 7
mkdir -p "$icons" && echo e >"$icons/e"
expect "the folder made again with a picture at once, one change" 8
sleep 0.3
echo f >"$icons/f"
expect "a picture in the folder made again" 9
mv "$icons" "$icons.away"
expect "the folder moved away" 10
mv "$icons.away" "$icons"
expect "and back" 11
echo g >"$icons/g"
expect "a picture in it, back" 12

# Nothing polls: with nothing changing, nothing is heard.
sleep 2
expect "quiet while nothing changes" 12

# The watcher ends with the shell, even when the shell is killed.
kill -KILL "$shell"
wait "$shell" 2>/dev/null || true
sleep 0.5
if pgrep -f "inotifywait.*$work" >/dev/null; then
  echo "FAIL the watcher outlives the shell"
  pkill -f "inotifywait.*$work" || true
  failures=$((failures + 1))
else
  echo "ok   the watcher ends with the shell"
fi

if ((failures)); then
  echo "folder-watch: $failures failed"
  sed -E 's/\x1b\[[0-9;]*m//g' "$work/log" | tail -20
  exit 1
fi
echo "folder-watch: all as expected"
