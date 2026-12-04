#!/bin/bash
# Settings › Notifications' command: each app's choice, and what is written to
# notifications.json for it (D-112, D-334). Runs in a made-up home.
# Usage: tests/settings-notifications.sh

set -euo pipefail

cd "$(dirname "$0")/.."
home=$(mktemp -d)
trap 'rm -rf "$home"' EXIT
export HOME=$home XDG_CONFIG_HOME=$home/config XDG_STATE_HOME=$home/state
mkdir -p "$XDG_STATE_HOME/karchy/notifications"
printf '%s\n' '{"app:karchy-storage":{"name":"Storage"},"app:signal":{"name":"Signal"}}' \
  >"$XDG_STATE_HOME/karchy/notifications/senders.json"
config=$XDG_CONFIG_HOME/karchy/notifications.json
helper=bin/karchy-settings-notifications
failures=0

check() {
  local name=$1 expected=$2 got=$3
  if [[ $got == "$expected" ]]; then
    echo "ok   $name"
  else
    echo "FAIL $name: expected $expected, got $got"
    failures=$((failures + 1))
  fi
}

# The mode `status` gives an app, and the mode the file holds for it.
mode() { "$helper" status | python3 -c 'import json, sys; print({a["id"]: a["mode"] for a in json.load(sys.stdin)["apps"]}[sys.argv[1]])' "$1"; }
written() { python3 -c 'import json, sys; print(json.load(open(sys.argv[1])).get("apps", {}).get(sys.argv[2], {}).get("mode", "-"))' "$config" "$1" 2>/dev/null || echo -; }

check "an app starts on Allow" allow "$(mode app:signal)"

"$helper" set app:signal priority Signal >/dev/null
check "Priority is kept" priority "$(mode app:signal)"
check "Priority is written" priority "$(written app:signal)"

"$helper" set app:signal allow >/dev/null
check "Allow is not written" - "$(written app:signal)"

"$helper" set app:signal silent >/dev/null
check "Silent, as before" silent "$(written app:signal)"
"$helper" set app:signal off >/dev/null
check "Off, as before" off "$(written app:signal)"

if "$helper" set app:signal loud >/dev/null 2>&1; then got=accepted; else got=refused; fi
check "an unknown mode is refused" refused "$got"

# A file written before Priority existed reads the same.
printf '%s\n' '{"apps":{"app:signal":{"mode":"silent","name":"Signal"}}}' >"$config"
check "an older file's Silent" silent "$(mode app:signal)"

((failures == 0)) || exit 1
