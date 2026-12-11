#!/bin/bash
# `karchy settings search` from a terminal finds what docs/using.md says it
# finds, and lists every setting of the index under its page's name (read
# from Settings.qml and the English catalog).
# Usage: tests/settings-search-cli.sh [repo root]
set -uo pipefail
root=$(realpath "${1:-.}")
export KARCHY_PATH=$root PATH=$root/bin:$PATH
pass=0 failures=0
check() { if [[ $2 == "$3" ]]; then pass=$((pass + 1)); else failures=$((failures + 1)); echo "FAIL: $1: got [$2] want [$3]"; fi; }
first() { karchy-settings-search "$@" 2>&1 | head -1 | cut -f1; }

check "hostname" "$(first hostname)" "About › Rename this computer"
check "snapshot" "$(first snapshot)" "Storage › Restore points"
check "brightness" "$(first brightness)" "Displays › Brightness"
check "wifi" "$(first wifi)" "Network › Saved networks"
check "two words" "$(first restore point)" "Storage › Restore points"
check "nothing found" "$(karchy-settings-search zzzz 2>&1; echo "exit $?")" 'No settings match "zzzz".
exit 1'
check "every setting listed" "$(karchy-settings-search --all | wc -l)" "$(jq length "$root/shell/plugins/settings/SearchIndex.json")"
check "every page named" "$(karchy-settings-search --all | cut -f1 | grep -c '^[A-Z][^›]* › ')" "$(jq length "$root/shell/plugins/settings/SearchIndex.json")"

echo "settings-search-cli: $pass passed, $failures failed"
((failures == 0))
