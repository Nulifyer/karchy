#!/bin/bash
# karchy-settings-startup on a made-up home and /etc/xdg: what is listed and
# left out, switching a system entry off (a Hidden=true copy) and on again
# (the copy goes), adding an installed app and removing it, and what is
# refused.
#   tests/settings-startup.sh [path to karchy-settings-startup]
set -u
P=$(realpath "${1:-$(dirname "$0")/../bin/karchy-settings-startup}")
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
fails=0
t() { local name=$1; shift; if "$@"; then echo "ok   $name"; else echo "FAIL $name"; fails=1; fi; }

mkdir -p "$T/bin" "$T/etc/autostart" "$T/home/.config" "$T/share/applications"
printf '#!/bin/bash\nexit 0\n' >"$T/bin/systemctl"
chmod +x "$T/bin/systemctl"
export PATH=$T/bin:$PATH HOME=$T/home XDG_CONFIG_HOME=$T/home/.config XDG_CONFIG_DIRS=$T/etc \
  XDG_DATA_HOME=$T/home/.local/share XDG_DATA_DIRS=$T/share XDG_CURRENT_DESKTOP=Hyprland

entry() { printf '[Desktop Entry]\nType=Application\nName=%s\nExec=%s\n%s' "$1" "$2" "${3:-}"; }
entry "Snapshot notices" "snap-notify" >"$T/etc/autostart/snap.desktop"
entry "GNOME only" "gsd" "OnlyShowIn=GNOME;
" >"$T/etc/autostart/gnome.desktop"
entry "VM agent" "vdagent" "NoDisplay=true
" >"$T/etc/autostart/agent.desktop"
entry "Skipped" "x" "X-systemd-skip=true
" >"$T/etc/autostart/skip.desktop"
entry "Signal" "signal-desktop %U" "Icon=signal-desktop
[Desktop Action New]
Name=New
Exec=signal-desktop --new
" >"$T/share/applications/signal.desktop"
entry "Settings helper" "x" "NoDisplay=true
" >"$T/share/applications/helper.desktop"
entry "btop++" "btop" "Terminal=true
" >"$T/share/applications/btop.desktop"

apps() { "$P" status | jq -r '[.apps[] | "\(.id):\(.enabled):\(.added)"] | join(" ")'; }

t "lists only what runs here and is meant to be seen" test "$(apps)" = "snap.desktop:true:false"
t "offers installed, visible apps with a window" test "$("$P" status | jq -r '[.installed[].id] | join(" ")')" = "signal.desktop"

"$P" set snap.desktop off >/dev/null
t "off: a copy with Hidden=true" grep -qx 'Hidden=true' "$T/home/.config/autostart/snap.desktop"
t "off: listed as off" test "$(apps)" = "snap.desktop:false:false"
"$P" set snap.desktop on >/dev/null
t "on again: the copy is gone" test ! -e "$T/home/.config/autostart/snap.desktop"
t "on again: listed as on" test "$(apps)" = "snap.desktop:true:false"

"$P" add signal.desktop >/dev/null
t "add: a copy in ~/.config/autostart" test -f "$T/home/.config/autostart/signal.desktop"
t "add: listed, on, removable" test "$(apps)" = "signal.desktop:true:true snap.desktop:true:false"
t "add: no longer offered" test "$("$P" status | jq -r '.installed | length')" = 0
"$P" set signal.desktop off >/dev/null
t "an added app off: still listed, off" test "$(apps)" = "signal.desktop:false:true snap.desktop:true:false"
t "the Hidden line goes in [Desktop Entry], not in an action" \
  test "$(sed -n '1,/^\[Desktop Action/p' "$T/home/.config/autostart/signal.desktop" | grep -c '^Hidden=true')" = 1
"$P" set signal.desktop on >/dev/null
t "an added app on: its copy stays" test -f "$T/home/.config/autostart/signal.desktop"
"$P" remove signal.desktop >/dev/null
t "remove: the copy is gone" test ! -e "$T/home/.config/autostart/signal.desktop"

err=$("$P" remove snap.desktop 2>&1); rc=$?
t "remove a system entry: refused" test "$rc:$err" = "2:This app is started by the system. Switch it off instead."
err=$("$P" add nothing.desktop 2>&1); rc=$?
t "add what isn't installed: refused" test "$rc" = 2
err=$("$P" set gnome.desktop off 2>&1); rc=$?
t "switch what isn't listed: refused" test "$rc" = 2

exit "$fails"
