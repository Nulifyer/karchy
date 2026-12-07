#!/bin/bash
# Task manager in a process of its own (D-351), without a session:
# karchy-shell sends karchy.task-manager to shell/task-manager.qml and the
# rest to the shell (a stand-in qs records the call); the manifest keeps it
# out of the shell; the user unit runs task-manager.qml with Quickshell's
# crash handler off, restarts it always and the session starts it; the
# Ctrl+Shift+Esc binding reaches it through its global shortcut, which only
# task-manager.qml registers; and karchy-task-manager opens btop when the
# process doesn't answer.
# Usage: tests/task-manager-process.sh
set -uo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
pass=0 fail=0
check() {
  if [[ $2 == "$3" ]]; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "FAIL $1: got [$2], want [$3]"; fi
}

t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
mkdir -p "$t/bin" "$t/karchy/shell" "$t/run"
touch "$t/karchy/shell/shell.qml" "$t/karchy/shell/task-manager.qml"
cat >"$t/bin/qs" <<'EOF'
#!/bin/bash
# The stand-in: which config the call went to, and the call.
while (($#)); do
  case $1 in
    -p) echo "config=$2"; shift 2 ;;
    --) shift; echo "call=$*"; exit 0 ;;
    *) shift ;;
  esac
done
EOF
chmod +x "$t/bin/qs"
call() {
  PATH="$t/bin:$PATH" KARCHY_PATH="$t/karchy" XDG_RUNTIME_DIR="$t/run" WAYLAND_DISPLAY=wayland-test \
    "$repo/bin/karchy-shell" "$@" 2>&1 | head -1
}
check "karchy.task-manager goes to its process" "$(call karchy.task-manager ping)" "config=$t/karchy/shell/task-manager.qml"
check "the shell's own targets stay the shell's" "$(call shell ping)" "config=$t/karchy/shell"

check "the manifest names its process" "$(jq -r .process "$repo/shell/plugins/task-manager/manifest.json")" "task-manager"
check "task-manager.qml loads the window" "$(grep -c 'source: "plugins/task-manager/Window.qml"' "$repo/shell/task-manager.qml")" "1"
check "task-manager.qml imports its folder" "$(grep -c '^import "plugins/task-manager"$' "$repo/shell/task-manager.qml")" "1"
check "task-manager.qml has the shell's app id" "$(grep -c '^//@ pragma AppId karchy-shell$' "$repo/shell/task-manager.qml")" "1"
check "task-manager.qml registers window.task-manager" "$(grep -c 'name: "window.task-manager"' "$repo/shell/task-manager.qml")" "1"

# The shortcut: listed, so helpers.lua dispatches it; the shell registers
# only its own kinds, so the window's process alone answers it.
check "the shortcut is listed" "$(grep -cx 'window task-manager' "$repo/default/karchy/shortcuts")" "1"
check "the shell doesn't register window shortcuts" \
  "$(grep -c '\["menu", "panel", "audio", "brightness", "ipc"\]' "$repo/shell/shell.qml")" "1"
check "Ctrl+Shift+Esc is Task manager's window" \
  "$(grep -c 'o.bind("CTRL + SHIFT + ESCAPE", "Task manager", { window = "task-manager" })' "$repo/karchy/hypr/bindings.lua")" "1"
check "helpers.lua dispatches a window" "$(grep -c 'shell_dispatcher("window", value.window, "karchy-" .. value.window)' "$repo/default/hypr/helpers.lua")" "1"

unit="$repo/default/systemd/user/karchy-task-manager.service"
check "the unit runs task-manager.qml" "$(grep -c 'quickshell -n -p .*shell/task-manager.qml' "$unit")" "1"
check "the unit turns Quickshell's crash handler off" "$(grep -c 'QS_DISABLE_CRASH_HANDLER=1' "$unit")" "1"
check "the unit restarts always" "$(grep -c '^Restart=always$' "$unit")" "1"
check "the unit never stops trying" "$(grep -c '^StartLimitIntervalSec=0$' "$unit")" "1"
check "the unit runs in the session slice" "$(grep -c '^Slice=session.slice$' "$unit")" "1"
check "the session starts it" "$(readlink "$repo/default/systemd/user/graphical-session.target.wants/karchy-task-manager.service")" \
  "../karchy-task-manager.service"
if command -v systemd-analyze >/dev/null; then
  check "the unit is valid" "$(systemd-analyze --user verify "$unit" 2>&1 | grep -v 'quickshell\|Command .* is not executable' | grep -c .)" "0"
fi

# karchy-task-manager: the page and row as JSON; btop when nothing answers.
cat >"$t/bin/karchy-shell" <<EOF
#!/bin/bash
echo "\$*" >>"$t/calls"
[[ -f $t/answers ]]
EOF
cat >"$t/bin/systemctl" <<EOF
#!/bin/bash
echo "systemctl \$*" >>"$t/calls"
EOF
cat >"$t/bin/karchy-launch-or-focus-tui" <<EOF
#!/bin/bash
echo "tui \$*" >>"$t/calls"
EOF
cat >"$t/bin/karchy-i18n" <<'EOF'
#!/bin/bash
printf %s "$1"
EOF
chmod +x "$t/bin/"*
launch() { rm -f "$t/calls"; PATH="$t/bin:$PATH" "$repo/bin/karchy-task-manager" "$@" >/dev/null 2>&1; echo $?; }

touch "$t/answers"
check "it opens the window" "$(launch processes vm:win11)" "0"
check "with the page and row" "$(head -1 "$t/calls")" 'karchy.task-manager open {"page":"processes","select":"vm:win11"}'
check "no page opens it as it is" "$(launch; head -1 "$t/calls")" $'0\nkarchy.task-manager open {}'
check "an unknown page is refused" "$(launch nonsense)" "2"
rm -f "$t/answers"
check "not answering: btop" "$(launch; tail -1 "$t/calls")" $'0\ntui btop'
check "not answering: it is started first" "$(grep -c 'systemctl --user start --no-block karchy-task-manager.service' "$t/calls")" "1"

check "the package installs the launcher entry" \
  "$(grep -c 'default/applications/karchy-task-manager.desktop' "$repo/packaging/pkgbuilds/karchy-task-manager/PKGBUILD")" "1"
check "karchy-desktop depends on it" "$(grep -c "^  'karchy-task-manager'$" "$repo/packaging/pkgbuilds/karchy-desktop/PKGBUILD")" "1"

echo "task-manager-process: $pass passed, $fail failed"
((fail == 0))
