#!/bin/bash
# Karchy.TaskManager (native/task-manager) on fixture computers, headless:
# tests/task-manager-native/roots.py builds the trees (calm, strain, no-gpu,
# gone) and checks.qml runs on each with KARCHY_TASK_MANAGER_ROOT pointing
# at it. Builds the module into native/task-manager/build when it isn't
# built yet; needs cmake, Qt 6 and qml6.
# Usage: tests/task-manager-native.sh
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
build=$repo/native/task-manager/build
if [[ ! -f $build/qml/Karchy/TaskManager/qmldir ]]; then
  cmake -S "$repo/native/task-manager" -B "$build" -DCMAKE_BUILD_TYPE=Release >/dev/null
fi
cmake --build "$build" -j"$(nproc)" >/dev/null

t=$(mktemp -d)
trap 'chmod -R u+rwX "$t"; rm -rf "$t"' EXIT

# KeyedRows handed lists that repeat a key (tests/task-manager-native/
# keyedrows.cpp), under AddressSanitizer and UndefinedBehaviorSanitizer
# where the compiler has them.
read -ra qt <<<"$(pkg-config --cflags --libs Qt6Core Qt6Test)"
san=()
asan=$(c++ -print-file-name=libasan.so)
if [[ $asan == /* && -e $asan ]]; then
  san=("-fsanitize=address,undefined" -fno-sanitize-recover=undefined -fno-omit-frame-pointer)
else
  asan=""
  echo "skip ASan and UBSan for KeyedRows: the compiler has no libasan"
fi
c++ -std=c++20 -fPIC -g -O1 -Wall "${san[@]}" -I"$repo/native/task-manager/src" \
  "$repo/tests/task-manager-native/keyedrows.cpp" "${qt[@]}" -o "$t/keyedrows"
# ASan stops unless its runtime is the first library loaded: preloaded.
rows=$(LD_PRELOAD=$asan QT_FORCE_STDERR_LOGGING=1 "$t/keyedrows" 2>&1 | grep -E "PASS|FAIL|ERROR|runtime error" || true)
echo "$rows"
[[ $rows == *"ALL PASS"* && $rows != *"FAIL"* && $rows != *"ERROR"* && $rows != *"runtime error"* ]]

# The graphs' line (tests/task-manager-native/stroke.cpp): as wide on a steep
# stretch and at a spike's peak as on a level one.
read -ra core <<<"$(pkg-config --cflags --libs Qt6Core)"
c++ -std=c++20 -fPIC -O1 -Wall -I"$repo/native/task-manager/src" \
  "$repo/tests/task-manager-native/stroke.cpp" "${core[@]}" -o "$t/stroke"
"$t/stroke"

python3 "$repo/tests/task-manager-native/roots.py" "$t" "$(id -u)"
# A process this person can't read: its files taken away (git keeps no
# such modes, so it is done here).
chmod 000 "$t/calm/proc/650/io" "$t/calm/proc/650/status"

out=""
for scenario in calm strain no-gpu gone; do
  # No session or system bus: unit descriptions from systemd stay out of
  # the fixture's names.
  out+=$(KARCHY_TASK_MANAGER_ROOT="$t/$scenario" XDG_DATA_HOME="$t/none" XDG_DATA_DIRS="$t/$scenario/usr/share" \
    DBUS_SESSION_BUS_ADDRESS=unix:path=/nonexistent DBUS_SYSTEM_BUS_ADDRESS=unix:path=/nonexistent \
    QML_XHR_ALLOW_FILE_READ=1 QML_XHR_ALLOW_FILE_WRITE=1 \
    QT_FORCE_STDERR_LOGGING=1 QT_QPA_PLATFORM=offscreen QML_IMPORT_PATH="$build/qml" \
    timeout 60 qml6 "$repo/tests/task-manager-native/checks.qml" -- "$(id -u)" "$t/$scenario" "$scenario" 2>&1 |
    grep -E "PASS|FAIL" | sed 's/^qml: //' || true)
  out+=$'\n'
done
echo "$out"
[[ $out != *"FAIL"* && $(grep -c "ALL PASS" <<<"$out") -eq 4 ]]
