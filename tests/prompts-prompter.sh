#!/bin/bash
# karchy-prompter (D-246) between gcr's client, oo7-daemon and a stand-in
# for the shell's prompt service, on a private session bus: see
# tests/prompts/prompter.py for what it checks. Needs dbus-run-session,
# gcr-4 (and oo7 for the keyring's own prompt).
# Usage: tests/prompts-prompter.sh
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
run=$(mktemp -d)
home=$(mktemp -d)
trap 'rm -rf "$run" "$home"' EXIT
out=$(XDG_RUNTIME_DIR=$run KARCHY_TEST_HOME=$home timeout 90 \
  dbus-run-session -- python3 -u "$repo/tests/prompts/prompter.py" "$repo" 2>&1 | grep -E "PASS|FAIL")
echo "$out"
[[ $out == *"ALL PASS"* ]]
