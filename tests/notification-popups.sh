#!/bin/bash
# The popup cards (shell/plugins/notifications/NotificationCard.qml) drawn offscreen by
# tools/shell-render through tools/shell-render.d/NotificationGallery.qml,
# which prints where each card is. Checks that a one-line card is as wide as
# its words and every other card as wide as the deck, that the cards keep to
# the side of the screen the deck hangs from (right, left, and laid out right
# to left), and that a stack placed by Layout.js draws a card behind the
# front one at the front's width until the stack opens.
# Needs quickshell; about 25 s.
# Usage: tests/notification-popups.sh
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

# render <name> <payload>: one picture of a scene; what the gallery printed
# is kept in <name>.log.
render() {
  "$repo/tools/shell-render" --log --wait 1500 --timeout 40 --out "$out" --payload "$2" \
    ../tools/shell-render.d/NotificationGallery.qml "$1:0x0" >"$out/$1.log" 2>&1
}
# A card's place as "x width", its far edge and its height.
card() { sed -n "s/.*RENDER card $2 \([0-9-]*\) [0-9-]* \([0-9]*\) [0-9]*$/\1 \2/p" "$out/$1.log"; }
edge() { sed -n "s/.*RENDER card $2 \([0-9-]*\) [0-9-]* \([0-9]*\) [0-9]*$/\1 \2/p" "$out/$1.log" | awk '{ print $1 + $2 }'; }
height() { sed -n "s/.*RENDER card $2 [0-9-]* [0-9-]* [0-9]* \([0-9]*\)$/\1/p" "$out/$1.log"; }
# A text's left edge and its right one in a shot's listing; "elided" where it was cut short.
left_of() { awk -F'\t' -v text="$2" '$5 == text { print $2; exit }' "$out/$1.txt"; }
right_of() { awk -F'\t' -v text="$2" '$5 == text { print $2 + $3; exit }' "$out/$1.txt"; }
cut_short() { awk -F'\t' -v text="$2" '$5 == text { print $4; exit }' "$out/$1.txt"; }
# What QML warned about (a binding loop, a missing property), but for the
# lines every offscreen run prints.
warnings() { grep -a 'WARN\|ERROR' "$out/$1.log" | grep -av 'built against Qt\|HYPRLAND_INSTANCE_SIGNATURE\|does not support setting window masks' | sed 's/\x1b\[[0-9;]*m//g'; }

# The cards one under another, hung from the right: t0 has text and buttons,
# t2 "Screenshot copied", t3 "Copied", t4 an app's "Ana is calling", t5 a
# line too long for one, t8 a title with text under it.
render toasts '{"scene":"toasts"}'
full=$(card toasts t0)
full=${full#* }
if [[ -z $full ]] || ((full < 200)); then
  echo "FAIL the gallery draws the popup cards: the first card is '$full' wide"
  sed 's/\x1b\[[0-9;]*m//g' "$out/toasts.log" | tail -20
  exit 1
fi
check "QML warns about nothing" "$(warnings toasts)" ""
for key in t1 t5 t6 t7 t8; do
  check "a card of more than one line is as wide as the deck ($key)" "$(card toasts $key)" "0 $full"
done
narrow=1
for key in t2 t3 t4; do
  place=$(card toasts $key)
  ((${place#* } < full)) || narrow=0
  check "a one-line card ends at the deck's right side ($key)" "$(edge toasts $key)" "$full"
done
check "a one-line card is narrower than the deck" "$narrow" 1
copied=$(card toasts t3) shot=$(card toasts t2)
if ((${copied#* } < ${shot#* })); then
  echo "PASS a shorter line is a narrower card"
else
  echo "FAIL a shorter line is a narrower card: 'Copied' is ${copied#* } wide, 'Screenshot copied' ${shot#* }"
  failures=$((failures + 1))
fi
# Its words are whole and inside it; the long line wraps in a full card.
for text in "Screenshot copied" "Copied" "Ana is calling"; do
  check "'$text' is not cut short" "$(cut_short toasts "$text")" ""
done
# The cards' places are the deck's; the listing's are the window's, which has
# the deck in its middle.
inset=$((($(sed -n '1s/.*(\([0-9]*\)x.*/\1/p' "$out/toasts.txt") - full) / 2))
shot_left=$(left_of toasts "Screenshot copied")
if [[ -n $shot_left ]] && ((shot_left > inset + ${shot% *})) && (($(right_of toasts "Screenshot copied") < inset + full)); then
  echo "PASS a one-line card's title is inside the card"
else
  echo "FAIL a one-line card's title is inside the card: the title starts at '$shot_left', the card at $((inset + ${shot% *}))"
  failures=$((failures + 1))
fi
if (($(height toasts t5) > $(height toasts t3))); then
  echo "PASS a line too long for the deck wraps in a full card"
else
  echo "FAIL a line too long for the deck wraps in a full card: it is $(height toasts t5) high, one line is $(height toasts t3)"
  failures=$((failures + 1))
fi

# Hung from the left side, and laid out right to left: the same widths, each
# card at the deck's side; right to left, the close button leads the title.
render left '{"scene":"toasts","side":"left"}'
render rtl '{"scene":"toasts","rtl":true}'
check "QML warns about nothing, hung from the left" "$(warnings left)" ""
check "QML warns about nothing, right to left" "$(warnings rtl)" ""
for key in t2 t3 t4; do
  check "hung from the left, a one-line card starts at the deck's left side ($key)" "$(card left $key)" "0 $(card toasts $key | cut -d' ' -f2)"
  check "right to left, a one-line card keeps its place and width ($key)" "$(card rtl $key)" "$(card toasts $key)"
done
if (($(left_of rtl "Screenshot copied") > $(left_of toasts "Screenshot copied"))); then
  echo "PASS right to left, a one-line card's title follows its close button"
else
  echo "FAIL right to left, a one-line card's title follows its close button: it starts at $(left_of rtl "Screenshot copied"), left to right at $(left_of toasts "Screenshot copied")"
  failures=$((failures + 1))
fi
check "right to left, 'Screenshot copied' is not cut short" "$(cut_short rtl "Screenshot copied")" ""

# A deck as the service stacks it: t0 to t2 are one app's (a one-line card in
# front of two with text), t3 karchy's own one line, t4 and t5 another app's
# (a one-line card behind one with text).
render deck '{"scene":"deck"}'
render open '{"scene":"deck","open":"signal"}'
render mail '{"scene":"deck","open":"mail"}'
render deckleft '{"scene":"deck","side":"left"}'
for shot in deck open mail deckleft; do
  check "QML warns about nothing ($shot)" "$(warnings $shot)" ""
done
front=$(card deck t0)
front=${front#* }
behind=$(card deck t1)
check "shut, a card behind a one-line front card is drawn at the front's width" "${behind#* }" "$front"
check "shut, a one-line card behind a full front card is drawn at the front's width" "$(card deck t5 | cut -d' ' -f2)" "$full"
check "open, each card of the stack has its own width" \
  "$(card open t0 | cut -d' ' -f2) $(card open t1 | cut -d' ' -f2) $(card open t2 | cut -d' ' -f2)" "$front $full $full"
check "open, the cards end at the deck's right side" "$(edge open t0) $(edge open t1) $(edge open t3)" "$full $full $full"
check "open, a one-line card behind has its own width again" "$(card mail t5 | cut -d' ' -f2)" "$front"
check "another stack stays shut" "$(card open t5 | cut -d' ' -f2)" "$full"
check "hung from the left, the stack's front card starts at the deck's left side" "$(card deckleft t0)" "0 $front"
# What takes the pointer: a strip a stack, as wide as its cards, from the
# deck's side; the gap between two as wide as the narrower.
toast=$(card deck t3)
toast=${toast#* }
check "shut, the pointer's strips are as wide as each stack's front card" \
  "$(sed -n 's/.*RENDER reach //p' "$out/deck.log" | awk '{ printf "%s%s+%s", (NR > 1 ? " " : ""), $1, $3 }')" \
  "$((full - front))+$front $((full - front))+$front $((full - toast))+$toast $((full - toast))+$toast 0+$full"
check "open, the open stack's strip is as wide as its widest card" \
  "$(sed -n 's/.*RENDER reach //p' "$out/open.log" | awk 'NR == 1 { print $1 "+" $3 }')" "0+$full"
check "hung from the left, the strips start at the deck's left side" \
  "$(sed -n 's/.*RENDER reach //p' "$out/deckleft.log" | awk '{ printf "%s", $1 }')" "00000"

if ((failures)); then
  echo "notification-popups: $failures failed"
  exit 1
fi
echo "notification-popups ok"
