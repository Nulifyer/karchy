#!/bin/bash
# The password card of the prompt service (shell/plugins/prompts/
# PasswordCard.qml, D-246) drawn offscreen by tools/shell-render through
# tests/prompts/CardHarness.qml, with keys pressed in its window. Checks
# that a new card drops what is typed in its first 250 ms (a key on its
# way to something else), that a request arriving while the
# person types waits instead of taking the card, and that the card says in
# the shell's words that an app is asking, never the administrator card's.
# Then the same card on the real prompt service (tests/prompts/
# ServiceHarness.qml) with a program on its socket (tests/prompts/asker.py):
# Escape closes the card at once, while the program still holds its
# connection, and the program's next question on that connection is a card
# of its own.
# Needs quickshell and python3; about 30 s.
# Usage: tests/prompts-card.sh
set -uo pipefail
# Drawn offscreen only: nothing here reaches a running desktop. Qt's GTK
# platform theme would look for one.
unset WAYLAND_DISPLAY HYPRLAND_INSTANCE_SIGNATURE DISPLAY QT_QPA_PLATFORMTHEME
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

# Keys in a card's first moment are dropped; typed after it, they are the
# answer. The second card is the one timed: it shows the instant the first
# is answered, so "bc" reaches it at once and "xyz" 400 ms later, in one
# step (a picture between them would add its own time).
got=$(render settle '{"first":{"kind":"password","text":"Unlock the Login keyring"},"later":{"kind":"password","text":"Unlock the SSH key"},"laterMs":0}' \
  "both:0x0:wait=600 text=a Return text=bc wait=400 text=xyz Return")
check "settle: keys in a card's first 250 ms are dropped, and ones typed after it are taken" "$got" \
  "$(printf '%s\n' '1 {"password":"a","choice":false}' '2 {"password":"xyz","choice":false}')"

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

# Cancel on the real service. The program reads its answer and holds the
# connection for 2.5 s before it asks again: the picture half a second after
# Escape has no card. A socket's path has room for 107 bytes: a short folder
# in the runtime dir, which is also the run's own, so no running shell's
# socket is touched.
run=$(mktemp -d "${XDG_RUNTIME_DIR:-/tmp}/kp.XXXXXX")
trap 'rm -rf "$out" "$run"' EXIT
timeout 40 python3 "$repo/tests/prompts/asker.py" "$run" 2.5 >"$out/asker.out" 2>&1 &
asker=$!
XDG_RUNTIME_DIR=$run "$repo/tools/shell-render" --wait 2000 --timeout 30 --out "$out/cancel" \
  ../tests/prompts/ServiceHarness.qml "asked:0x0" "cancelled:0x0:Escape" "again:0x0:wait=2600" \
  "answered:0x0:text=pw Return wait=400" >"$out/cancel.render" 2>&1
wait "$asker"
shown_in() { cut -f5 "$out/cancel/$1.txt" 2>/dev/null | grep -c "$2"; }
check "cancel: the card is asked" "$(shown_in asked '^Unlock the Login keyring$')" 1
check "cancel: Escape closes the card at once, the program still connected" \
  "$(shown_in cancelled 'Unlock the Login keyring\|An app is asking for a password')" 0
check "cancel: the program's next question is a card of its own" "$(shown_in again '^Unlock the SSH key$')" 1
check "cancel: answered, the card is gone when the program lets go" "$(shown_in answered 'An app is asking for a password')" 0
check "cancel: the program got both answers on one connection" "$(cat "$out/asker.out")" \
  "$(printf '%s\n' 'ANSWER {"cancel":true,"checks":{}}' 'ANSWER {"password":"pw","choice":false}')"

if ((failures == 0)); then echo "ALL PASS"; else echo "$failures FAILED"; exit 1; fi
