#!/bin/bash
# The password card of the prompt service (shell/plugins/prompts/
# PasswordCard.qml, D-246) drawn offscreen by tools/shell-render through
# tests/prompts/CardHarness.qml, with keys pressed in its window. Checks
# that a new card drops what is typed in its first 800 ms (the end of a
# password typed for something else), that a request arriving while the
# person types waits instead of taking the card, and that the card says in
# the shell's words that an app is asking, never the administrator card's.
# Needs quickshell; about 15 s.
# Usage: tests/prompts-card.sh
set -uo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT

failures=0
check() {
  local name=$1 got=$2 want=$3
  if [[ $got == "$want" ]]; then
    echo "PASS $name"
  else
    echo "FAIL $name: got '$got', want '$want'"
    failures=$((failures + 1))
  fi
}

render() {
  local dir=$1 payload=$2
  shift 2
  "$repo/tools/shell-render" --log --wait 1 --timeout 30 --out "$out/$dir" --payload "$payload" \
    ../tests/prompts/CardHarness.qml "$@" 2>&1 | sed -n 's/.*RENDER answer //p'
}

# Keys in the first moment are dropped; typed after it, they are the answer.
got=$(render settle '{"first":{"kind":"password","text":"Unlock the Login keyring"}}' \
  "early:0x0:text=abc Return" "late:0x0:wait=900 text=xyz Return")
check "settle: keys in the first 800 ms are dropped" "$got" '1 {"password":"xyz","choice":false}'

# The card the person is typing into stays; the newer one waits, then has
# its own first moment.
got=$(render queue '{"first":{"kind":"password","text":"Unlock the Login keyring"},"later":{"kind":"password","text":"Unlock the SSH key"},"laterMs":1500}' \
  "typing:0x0:wait=900 text=ab wait=700" "answered:0x0:text=c Return text=zz Return" "next:0x0:wait=900 text=q Return")
check "queue: the first card keeps its keys, the next waits" "$got" \
  "$(printf '%s\n' '1 {"password":"abc","choice":false}' '2 {"password":"q","choice":false}')"
shown=$(cut -f5 "$out/queue/typing.txt")
check "queue: the first card is shown while typing" "$(grep -c 'Unlock the Login keyring' <<<"$shown")" 1
check "queue: the second is counted as waiting" "$(grep -c '1 more waiting' <<<"$shown")" 1
check "queue: the second is not shown" "$(grep -c 'Unlock the SSH key' <<<"$shown")" 0

# The shell's heading, never the administrator card's, whatever the request says.
got=$(render words '{"first":{"kind":"password","title":"Do you want to allow this change?","text":"Do you want to allow this change?","app":"polkit"}}' \
  "card:0x0")
words=$(cut -f5 "$out/words/card.txt")
check "words: the shell's heading" "$(sed -n 2p <<<"$words")" "An app is asking for a password"
check "words: the app's words under it" "$(sed -n 3p <<<"$words")" "Do you want to allow this change?"
check "words: no Allow button" "$(grep -c '^Allow$' <<<"$words")" 0

if ((failures == 0)); then echo "ALL PASS"; else echo "$failures FAILED"; exit 1; fi
