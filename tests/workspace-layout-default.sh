#!/bin/bash
# karchy-hyprland-workspace-layout-default with stand-ins for Hyprland and the
# shell: the choice is saved as the default, every workspace's own layout is
# dropped (the user, 2026-11-30: it applies to all workspaces, D-159), Hyprland
# is reloaded and the notification says what happened.
# Usage: tests/workspace-layout-default.sh [repo root]
set -uo pipefail
root=$(realpath "${1:-.}")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
pass=0 failures=0
check() { if [[ $2 == "$3" ]]; then pass=$((pass + 1)); else failures=$((failures + 1)); echo "FAIL: $1: got [$2] want [$3]"; fi; }

mkdir -p "$tmp/bin" "$tmp/state"
for name in karchy-restart-hyprctl karchy-shell karchy-notification-send hyprctl; do
  cat >"$tmp/bin/$name" <<'FAKE'
#!/bin/bash
echo "$(basename "$0") $*" >>"$FAKE_LOG"
case $(basename "$0") in
  karchy-notification-send) echo 7 ;;
  hyprctl) echo '{"str":"dwindle"}' ;;
esac
FAKE
  chmod +x "$tmp/bin/$name"
done
export PATH="$tmp/bin:$root/bin:$PATH" KARCHY_PATH=$root XDG_STATE_HOME=$tmp/state FAKE_LOG=$tmp/log LANG=C LC_ALL=C
unset LANGUAGE
layouts=$tmp/state/karchy/workspace-layouts
set_default() { karchy-hyprland-workspace-layout-default "$@"; }

check "no saved default: Hyprland's own layout" "$(set_default)" "dwindle"

# Workspaces 1 and 12 have layouts of their own: one from the bar's button,
# one saved by an earlier karchy because the workspace had windows.
mkdir -p "$layouts"
echo 'o.workspace_mode({ workspace = "1", mode = "dwindle" })' >"$layouts/1.lua"
echo 'o.workspace_mode({ workspace = "12", mode = "scrolling" })' >"$layouts/12.lua"
: >"$FAKE_LOG"
set_default floating
check "exit status" "$?" "0"
check "the default is saved" "$(cat "$layouts/default.lua")" 'o.workspace_mode({ default = "floating" })'
check "no workspace keeps a layout of its own" "$(ls "$layouts")" "default.lua"
check "the default reads back" "$(set_default)" "floating"
check "Hyprland is reloaded" "$(grep -c '^karchy-restart-hyprctl' "$FAKE_LOG")" "1"
check "the notification says what happened" "$(grep -c 'karchy-notification-send .*Windows now float on every workspace' "$FAKE_LOG")" "1"

: >"$FAKE_LOG"
echo 'o.workspace_mode({ workspace = "2", mode = "floating" })' >"$layouts/2.lua"
set_default dwindle
check "back to tiling: the default" "$(cat "$layouts/default.lua")" 'o.workspace_mode({ default = "dwindle" })'
check "back to tiling: no layouts of their own" "$(ls "$layouts")" "default.lua"
check "back to tiling: the notification" "$(grep -c 'karchy-notification-send .*Windows now tile on every workspace' "$FAKE_LOG")" "1"

: >"$FAKE_LOG"
set_default sideways 2>/dev/null
check "an unknown layout is refused" "$?" "1"
check "and changes nothing" "$(cat "$layouts/default.lua") $(wc -l <"$FAKE_LOG")" 'o.workspace_mode({ default = "dwindle" }) 0'

echo "workspace-layout-default: $pass passed, $failures failed"
(( failures == 0 ))
