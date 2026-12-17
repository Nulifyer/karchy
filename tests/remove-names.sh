#!/bin/bash
# Removing a web app or a launcher entry takes a name, never a path: a name
# with a folder in it deletes nothing outside the applications folder, and a
# launcher entry's id is never read as an option or as two lines. A web app
# found in the applications folder is still removed with its icon. The scripts
# run for real in a scratch home.
# Usage: tests/remove-names.sh [checkout]   (default: this checkout)
root=${1:-$(cd "$(dirname "$0")/.." && pwd)}
fails=0
ok() { echo "ok   $1"; }
bad() { echo "FAIL $1"; fails=1; }
check() {
  local name=$1 want=$2 got=$3
  if [[ $got == "$want" ]]; then ok "$name"; else bad "$name: got [$got], want [$want]"; fi
}
there() { [[ -e $1 ]] && echo kept || echo gone; }

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export HOME=$work/home STATE=$work/state KARCHY_PATH=$root KARCHY_REMOVE_NOTIFY=false
export PATH="$work/bin:$root/bin:/usr/bin:/bin" LANG=C.UTF-8 LC_ALL=C.UTF-8 LANGUAGE=en
unset XDG_DATA_HOME XDG_DATA_DIRS
apps=$HOME/.local/share/applications
icons=$HOME/.local/share/icons/hicolor/256x256/apps
mkdir -p "$work/bin" "$STATE" "$apps/nested" "$apps/icons" "$icons"

# Nothing here may uninstall or ask: every such call is kept.
# shellcheck disable=SC2016 # the quoted script is for the stand-in
for cmd in update-desktop-database pacman flatpak sudo karchy-notification-send karchy-launch-floating-terminal-with-presentation; do
  printf '#!/bin/bash\necho "%s $*" >>"$STATE/log"\nexit 1\n' "$cmd" >"$work/bin/$cmd"
  chmod 755 "$work/bin/$cmd"
done
: >"$STATE/log"

web_app() { # <file> : a launcher karchy's web app installer would have written
  printf '[Desktop Entry]\nType=Application\nName=App\nExec=karchy-launch-webapp https://example.com\n' >"$1"
}
plain_app() {
  printf '[Desktop Entry]\nType=Application\nName=App\nExec=some-app\n' >"$1"
}

# --- karchy-webapp-remove ---
web_app "$apps/My App.desktop"
: >"$icons/my-app.png"
karchy-webapp-remove "My App" >/dev/null 2>&1; status=$?
check "a web app is removed: exit 0" 0 "$status"
check "a web app is removed: its launcher" gone "$(there "$apps/My App.desktop")"
check "a web app is removed: its icon" gone "$(there "$icons/my-app.png")"

web_app "$apps/nested/Deep.desktop"
karchy-webapp-remove Deep >/dev/null 2>&1
check "a web app in a folder of the applications folder is removed" gone "$(there "$apps/nested/Deep.desktop")"

# Files a path in the name would reach: one above the applications folder, one
# above each icon folder.
plain_app "$HOME/.local/victim.desktop"
: >"$HOME/.local/share/icons/hicolor/victim.png"
: >"$HOME/.local/share/victim.png"
out=$(karchy-webapp-remove ../../victim 2>&1); status=$?
check "a name with a folder in it is refused: exit 1" 1 "$status"
check "a name with a folder in it is refused: says so" "Not a web app's name: ../../victim" "$out"
check "a name with a folder in it: the launcher it points at stays" kept "$(there "$HOME/.local/victim.desktop")"
check "a name with a folder in it: the icon it points at stays" kept "$(there "$HOME/.local/share/icons/hicolor/victim.png")"
check "a name with a folder in it: the old icon it points at stays" kept "$(there "$HOME/.local/share/victim.png")"

out=$(karchy-webapp-remove .. 2>&1); status=$?
check "the name .. is refused" "1 Not a web app's name: .." "$status $out"

# --- karchy-remove-launcher-entry ---
plain_app "$apps/mine.desktop"
karchy-remove-launcher-entry mine.desktop Mine >/dev/null 2>&1; status=$?
check "a launcher of the person's own is removed" "0 gone" "$status $(there "$apps/mine.desktop")"

# An id that climbs out of the folder to a web app's launcher used to remove
# the same-named launcher inside it.
web_app "$HOME/.local/share/other.desktop"
plain_app "$apps/other.desktop"
out=$(karchy-remove-launcher-entry ../other Other 2>&1); status=$?
check "an id with a folder in it is refused: exit 1" 1 "$status"
check "an id with a folder in it is refused: says so" "Not a launcher entry: ../other" "$out"
check "an id with a folder in it: the launcher of that name stays" kept "$(there "$apps/other.desktop")"
check "an id with a folder in it: the file it points at stays" kept "$(there "$HOME/.local/share/other.desktop")"

: >"$STATE/log"
for id in -x .. . .desktop $'one\ntwo'; do
  out=$(karchy-remove-launcher-entry "$id" Name 2>&1); status=$?
  check "the id [${id//$'\n'/\\n}] is refused" "1 Not a launcher entry: $id" "$status $out"
done
check "a refused id asks nothing of pacman, flatpak or a terminal" "" "$(cat "$STATE/log")"

(( fails == 0 )) && echo "remove-names: all as expected"
exit "$fails"
