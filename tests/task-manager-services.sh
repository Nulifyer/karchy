#!/bin/bash
# Karchy.TaskManager's ServiceList against a stand-in systemd
# (tests/task-manager-native/fake-systemd.py) on a private session bus: see
# tests/task-manager-native/services.qml for what it checks. Then once with
# no bus at all. Builds the module when it isn't built yet; needs cmake,
# Qt 6, qml6, dbus-run-session and python-gobject.
# Usage: tests/task-manager-services.sh
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
build=$repo/native/task-manager/build
if [[ ! -f $build/qml/Karchy/TaskManager/qmldir ]]; then
  cmake -S "$repo/native/task-manager" -B "$build" -DCMAKE_BUILD_TYPE=Release >/dev/null
fi
cmake --build "$build" -j"$(nproc)" >/dev/null

t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
export QT_FORCE_STDERR_LOGGING=1 QT_QPA_PLATFORM=offscreen QML_IMPORT_PATH="$build/qml"

# shellcheck disable=SC2016 # $1 and $2 are the inner shell's
out=$(timeout 60 dbus-run-session -- bash -c '
  python3 "$1/tests/task-manager-native/fake-systemd.py" "$2" & fake=$!
  gdbus wait --session --timeout 10 org.freedesktop.systemd1
  qml6 "$1/tests/task-manager-native/services.qml" -- present
  kill "$fake"' _ "$repo" "$t" 2>&1 | grep -E "PASS|FAIL" | sed "s/^qml: //" || true)
out+=$'\n'
out+=$(DBUS_SESSION_BUS_ADDRESS=unix:path=/nonexistent timeout 30 qml6 "$repo/tests/task-manager-native/services.qml" -- absent 2>&1 |
  grep -E "PASS|FAIL" | sed "s/^qml: //" || true)
# A unit systemd loads for a moment is read at most once, never loaded
# over and over by reading it.
loads=$(cat "$t/loads" 2>/dev/null || echo 0)
if (( loads >= 1 && loads <= 2 )); then
  out+=$'\nPASS services: a unit loaded for a moment isn\'t loaded again and again'
else
  out+=$'\nFAIL services: a unit loaded for a moment was loaded '"$loads"' times'
fi
echo "$out"
[[ $out != *"FAIL"* && $(grep -c "ALL PASS" <<<"$out") -eq 2 ]]
