#!/bin/bash
# Files in a process of its own (D-211), without a session: karchy-shell sends
# karchy.files and karchy.drives to shell/files.qml and everything else to the
# shell (a stand-in qs records the call), and the pieces agree: the manifest
# keeps Files out of the shell, the registry skips such a plugin, the user
# unit runs files.qml with Quickshell's crash handler off and restarts it,
# and the session starts it.
# Usage: tests/files-process.sh
set -uo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
pass=0 fail=0
check() {
  if [[ $2 == "$3" ]]; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "FAIL $1: got [$2], want [$3]"; fi
}

t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
mkdir -p "$t/bin" "$t/karchy/shell" "$t/run"
touch "$t/karchy/shell/shell.qml" "$t/karchy/shell/files.qml"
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
check "karchy.files goes to Files' process" "$(call karchy.files ping)" "config=$t/karchy/shell/files.qml"
check "karchy.drives goes to Files' process" "$(call karchy.drives eject /dev/sdb PHOTOS)" "config=$t/karchy/shell/files.qml"
check "the shell's own targets stay the shell's" "$(call shell ping)" "config=$t/karchy/shell"
check "a plugin target stays the shell's" "$(call karchy.menu toggle)" "config=$t/karchy/shell"

check "the manifest names Files' process" "$(jq -r .process "$repo/shell/plugins/files/manifest.json")" "files"
check "the registry skips a plugin of another process" \
  "$(grep -c 'manifest.process !== undefined && manifest.process !== "shell"' "$repo/shell/services/PluginRegistry.qml")" "1"
check "files.qml loads Files' service and window" \
  "$(grep -cE 'source: "plugins/files/(Service|Window).qml"' "$repo/shell/files.qml")" "2"
check "files.qml imports Files' folder, so its types are known" "$(grep -c '^import "plugins/files"$' "$repo/shell/files.qml")" "1"
check "files.qml has the shell's app id" "$(grep -c '^//@ pragma AppId karchy-shell$' "$repo/shell/files.qml")" "1"

unit="$repo/default/systemd/user/karchy-files.service"
check "the unit runs files.qml" "$(grep -c 'quickshell -n -p .*shell/files.qml' "$unit")" "1"
check "the unit turns Quickshell's crash handler off" "$(grep -c 'QS_DISABLE_CRASH_HANDLER=1' "$unit")" "1"
check "the unit restarts on a crash" "$(grep -c '^Restart=on-failure$' "$unit")" "1"
check "a clean stop forgets the open folders, a crash keeps them" "$(grep -c 'SERVICE_RESULT" = success ] && rm -f .*karchy-files-windows.json' "$unit")" "1"
check "files.qml brings the folders back" "$(grep -c 'karchy-files-windows.json' "$repo/shell/files.qml")" "1"
check "the session starts it" "$(readlink "$repo/default/systemd/user/graphical-session.target.wants/karchy-files.service")" \
  "../karchy-files.service"
if command -v systemd-analyze >/dev/null; then
  check "the unit is valid" "$(systemd-analyze --user verify "$unit" 2>&1 | grep -v 'quickshell\|Command .* is not executable' | grep -c .)" "0"
fi

echo "files-process: $pass passed, $fail failed"
((fail == 0))
