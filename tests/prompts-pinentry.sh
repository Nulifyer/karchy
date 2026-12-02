#!/bin/bash
# karchy-pinentry (D-246) against a stand-in for the shell's prompt service,
# and through gpg-agent when gpg is installed: see tests/prompts/pinentry.py.
# Usage: tests/prompts-pinentry.sh
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
run=$(mktemp -d)
trap 'rm -rf "$run"' EXIT
out=$(XDG_RUNTIME_DIR=$run timeout 120 python3 -u "$repo/tests/prompts/pinentry.py" "$repo" 2>&1 | grep -E "PASS|FAIL")
echo "$out"
[[ $out == *"ALL PASS"* ]]
