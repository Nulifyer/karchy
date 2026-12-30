#!/bin/bash
# karchy-reminder: a reminder is a transient systemd user timer; when it fires
# its notification has Snooze, which sets the same words again in 5 minutes,
# quietly. A snoozed reminder is listed and cancelled like any other.
# Stand-ins for systemd-run, systemctl, busctl, karchy-i18n and karchy-shell
# record what they are given; nothing reaches the real session.
# Usage: tests/reminder.sh [repo root]
set -uo pipefail
root=$(realpath "${1:-.}")
pass=0 failures=0
check() { if [[ $2 == "$3" ]]; then pass=$((pass + 1)); else failures=$((failures + 1)); echo "FAIL: $1:"$'\n'"  got  [$2]"$'\n'"  want [$3]"; fi; }

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
fakes=$tmp/bin log=$tmp/log
mkdir -p "$fakes" "$log" "$tmp/run"
export XDG_RUNTIME_DIR=$tmp/run LOG=$log

# Each call is one file of NUL-separated arguments, so the fired script can
# be run again from what systemd-run was given.
cat >"$fakes/systemd-run" <<'EOF'
#!/bin/bash
printf '%s\0' "$@" >"$LOG/systemd-run.$(ls "$LOG" | grep -c '^systemd-run')"
EOF
# list-timers answers from $LOG/timers (unit<TAB>seconds from now); stop is
# recorded.
cat >"$fakes/systemctl" <<'EOF'
#!/bin/bash
if [[ $* == *list-timers*--output=json* ]]; then
  now=$(date +%s)
  jq -Rn --argjson now "$now" '[inputs | split("\t") | {unit: .[0], next: (($now + (.[1] | tonumber)) * 1000000)}]' <"$LOG/timers" 2>/dev/null || echo '[]'
elif [[ $* == *stop* ]]; then
  echo "$*" >>"$LOG/stopped"
fi
EOF
cat >"$fakes/busctl" <<'EOF'
#!/bin/bash
printf '%s\0' "$@" >"$LOG/busctl.$(ls "$LOG" | grep -c '^busctl')"
EOF
cat >"$fakes/karchy-i18n" <<'EOF'
#!/bin/bash
[[ $1 == --count ]] && shift 2
echo "$*"
EOF
printf '#!/bin/bash\n' >"$fakes/karchy-shell"
printf '#!/bin/bash\necho "$*" >>%q\n' "$log/toasts" >"$fakes/karchy-osd"
ln -s "$root/bin/karchy-toast" "$fakes/karchy-toast"
printf '#!/bin/bash\necho G\n' >"$fakes/karchy-icon"
ln -s "$root/bin/karchy-notification-send" "$fakes/karchy-notification-send"
ln -s "$root/bin/karchy-reminder" "$fakes/karchy-reminder"
chmod +x "$fakes"/*
export PATH=$fakes:$PATH

args() { tr '\0' '\n' <"$1"; }
# The notification a busctl call sent: summary, body, and its karchy hints.
sent() {
  local -a a
  mapfile -d '' a <"$1"
  local summary=${a[11]} body=${a[12]} hints="" i
  for ((i = 15; i < ${#a[@]} - 1; i += 3)); do
    case ${a[i]} in
    karchy-actions | karchy-exec-argv | karchy-priority) hints+=" ${a[i]}=${a[i + 2]}" ;;
    esac
  done
  echo "$summary|$body|${hints# }"
}
# How many calls of one stand-in were made.
calls() { local n=0 f; for f in "$log/$1".*; do [[ -e $f ]] && n=$((n + 1)); done; echo "$n"; }
reset() { rm -f "${log:?}"/*; rm -rf "$tmp/run/karchy-reminders"; }

# A reminder with words: one timer for 30 minutes, the words kept beside it,
# and a toast.
reset
karchy-reminder 30 "Check the oven"
mapfile -t run < <(args "$log/systemd-run.0")
check "the timer runs for 30 minutes" "${run[3]}" "--on-active=30m"
check "the unit is named by its minutes" "$([[ ${run[4]} =~ ^--unit=karchy-reminder-30m-[0-9]+-[0-9]+$ ]] && echo yes)" "yes"
unit=${run[4]#--unit=}
check "the words are kept beside it" "$(cat "$tmp/run/karchy-reminders/$unit.message")" "Check the oven"
check "a toast says it is set" "$(cat "$log/toasts")" "-i reminder -m reminder.customInMinutes Check the oven 30"
check "and no notification does" "$(calls busctl)" "0"

# When it fires: the words, with Snooze 5 min. A click on the card only
# closes it (no click command), and the button runs `karchy-reminder snooze`
# with the words as one argument.
reset
bash -c "${run[7]}" "${run[@]:8}"
check "the fired reminder has Snooze and no click command" "$(sent "$log/busctl.0")" \
  'reminder.title|Check the oven|karchy-priority=true karchy-actions=[{"label":"reminder.snooze 5","argv":["karchy-reminder","snooze","Check the oven"]}]'

# Snooze: the same words in 5 minutes, saying nothing.
reset
karchy-reminder snooze "Check the oven"
mapfile -t run < <(args "$log/systemd-run.0")
check "a snooze runs for 5 minutes" "${run[3]}" "--on-active=5m"
snoozed=${run[4]#--unit=}
check "a snooze keeps the words" "$(cat "$tmp/run/karchy-reminders/$snoozed.message")" "Check the oven"
check "a snooze says nothing" "$(calls busctl)$(cat "$log/toasts" 2>/dev/null)" "0"
bash -c "${run[7]}" "${run[@]:8}"
check "a snoozed reminder can be snoozed again" "$(sent "$log/busctl.0")" \
  'reminder.title|Check the oven|karchy-priority=true karchy-actions=[{"label":"reminder.snooze 5","argv":["karchy-reminder","snooze","Check the oven"]}]'

# Words that read like options stay words.
reset
karchy-reminder snooze "--help me" >/dev/null
check "a snooze's words that start with a dash" "$(cat "$tmp/run/karchy-reminders/"*.message)" "--help me"

# Pressed twice (on the popup and in the panel's history): one reminder.
reset
karchy-reminder snooze "Tea"
first=$(args "$log/systemd-run.0" | sed -n 5p)
printf '%s.timer\t300\n' "${first#--unit=}" >"$log/timers"
karchy-reminder snooze "Tea"
check "a second Snooze within a minute sets nothing" "$(calls systemd-run)" "1"
check "and says nothing" "$(calls busctl)$(cat "$log/toasts" 2>/dev/null)" "0"

# Listed with the others, by its words and new time, and cancelled as they are.
reset
mkdir -p "$tmp/run/karchy-reminders"
printf 'Check the oven' >"$tmp/run/karchy-reminders/$snoozed.message"
printf '%s.timer\t300\nkarchy-reminder-30m-1-1.timer\t1200\n' "$snoozed" >"$log/timers"
json=$(karchy-reminder show --json)
check "the snoozed reminder is listed" "$(jq -c '[.count, .reminders[0].label, .reminders[0].minutes, .reminders[0].unit]' <<<"$json")" \
  "[2,\"Check the oven\",5,\"$snoozed\"]"
check "at its new time" "$(jq -r '.reminders[0].atTime' <<<"$json")" "$(date -d '+300 seconds' +%-H:%M)"
karchy-reminder cancel "$snoozed"
check "cancel stops its timer" "$(cat "$log/stopped")" "--user stop $snoozed.timer"
check "and drops its words" "$([[ -e $tmp/run/karchy-reminders/$snoozed.message ]] && echo kept || echo gone)" "gone"

# Snooze needs the words it puts off.
reset
karchy-reminder snooze >/dev/null
check "snooze without words is refused" "$?" "1"

# Without --click-closes a click runs the first button, as before.
reset
karchy-notification-send "Hi" --action Open xdg-open --with /x
check "a click runs the first button" "$(sent "$log/busctl.0")" \
  'Hi||karchy-actions=[{"label":"Open","argv":["xdg-open","/x"]}] karchy-exec-argv=["xdg-open","/x"]'

echo "reminder: $pass passed, $failures failed"
((failures == 0))
