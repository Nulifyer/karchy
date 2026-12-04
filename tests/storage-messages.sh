#!/bin/bash
# What karchy's storage commands say where they stop early, in English from
# en/cli.json (karchy-i18n): a disk-health warning that is gone, and its
# folder missing. Nothing here touches a disk.
# Usage: tests/storage-messages.sh [repo root]
set -uo pipefail
root=$(realpath "${1:-.}")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
pass=0 failures=0
check() { if [[ $2 == "$3" ]]; then pass=$((pass + 1)); else failures=$((failures + 1)); echo "FAIL: $1: got [$2] want [$3]"; fi; }
export KARCHY_PATH=$root XDG_CONFIG_HOME=$tmp/config PATH=$root/bin:$PATH KARCHY_DISK_HEALTH_DIR=$tmp/none

check "a warning that is gone" "$(karchy-disk-health details sda 2>&1; echo "exit $?")" \
  "That warning is gone: the problem was not found again.
exit 0"
check "no warnings folder" "$(karchy-disk-health watch 2>&1; echo "exit $?")" \
  "karchy-disk-health: $tmp/none is missing (karchy-settings creates it)
exit 1"
check "the speed test's failed phase" "$(karchy-i18n speedtest.readFailed; echo; karchy-i18n speedtest.writeFailed)" \
  "Disk read test failed before finishing
Disk write test failed before finishing"
check "a cleanup that failed" "$(karchy-i18n storageCleanup.trashFailed)" "Some things in the Trash could not be deleted."

echo "storage-messages: $pass passed, $failures failed"
((failures == 0))
