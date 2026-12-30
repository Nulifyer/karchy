#!/bin/bash
# Omasnap's "Screenshot saved" notification: a click edits the screenshot on
# the focused display. omarchy-notification-send moves Omasnap's Edit button
# (--action <label> omasnap --recent <id>) first, since a click runs the first
# button, and has it run karchy-capture-screenshot-edit, which names the
# focused monitor to Omasnap. Everything else passes through as it came.
# The arguments are the ones Omasnap 1.25 sends; a stand-in
# karchy-notification-send prints what it is given.
# Usage: tests/screenshot-notification.sh [repo root]
set -uo pipefail
root=$(realpath "${1:-.}")
pass=0 failures=0
check() { if [[ $2 == "$3" ]]; then pass=$((pass + 1)); else failures=$((failures + 1)); echo "FAIL: $1:"$'\n'"  got  [$2]"$'\n'"  want [$3]"; fi; }

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cat >"$tmp/karchy-notification-send" <<'EOF'
#!/bin/bash
printf '[%s]' "$@"
EOF
cat >"$tmp/karchy-hyprland-monitor-focused" <<'EOF'
#!/bin/bash
echo DP-1
EOF
cat >"$tmp/omasnap" <<'EOF'
#!/bin/bash
printf '[%s]' "$@"
EOF
chmod +x "$tmp"/*
send() { PATH=$tmp:$PATH bash "$root/system/omarchy-compat/omarchy-notification-send" "$@"; }

check "Edit comes first and runs karchy's editor command" \
  "$(send -g "" --app-name omasnap -t 7000 "Screenshot saved" "3,840 × 1,600 · 932.0 kB" --image /s/a.png \
    --action Open xdg-open --action Edit /usr/bin/omasnap --recent 30fd --with "/s/my shot.png")" \
  "[--priority][-u][normal][-g][][--app-name][omasnap][-t][7000][Screenshot saved][3,840 × 1,600 · 932.0 kB][--image][/s/a.png][--action][Edit][karchy-capture-screenshot-edit][--recent][30fd][--action][Open][xdg-open][--with][/s/my shot.png]"

check "an Edit that is first already stays first" \
  "$(send "Screenshot saved" --action Edit omasnap --recent 30fd --action Open xdg-open --with /s/a.png)" \
  "[--priority][-u][normal][Screenshot saved][--action][Edit][karchy-capture-screenshot-edit][--recent][30fd][--action][Open][xdg-open][--with][/s/a.png]"

check "another app's buttons are left alone" \
  "$(send "Hi" --action Open xdg-open --action Show foo --with /x)" \
  "[--priority][-u][normal][Hi][--action][Open][xdg-open][--action][Show][foo][--with][/x]"

check "text that reads like an option is left alone" \
  "$(send "Hello" "--action body")" \
  "[--priority][-u][normal][Hello][--action body]"

check "an app's own urgency still wins" \
  "$(send -u critical "Hi" --exec foo bar)" \
  "[--priority][-u][normal][-u][critical][Hi][--exec][foo][bar]"

check "the editor opens on the focused monitor" \
  "$(PATH=$tmp:$PATH "$root/bin/karchy-capture-screenshot-edit" --recent 30fd "/s/my shot.png")" \
  "[--handoff-monitor][DP-1][--recent][30fd][/s/my shot.png]"

printf '#!/bin/bash\nexit 1\n' >"$tmp/karchy-hyprland-monitor-focused"
check "without Hyprland the editor opens where Omasnap puts it" \
  "$(PATH=$tmp:$PATH "$root/bin/karchy-capture-screenshot-edit" /s/a.png)" \
  "[/s/a.png]"

echo "screenshot-notification: $pass passed, $failures failed"
((failures == 0))
