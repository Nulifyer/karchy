#!/bin/bash
# The lid while a laptop is docked: karchy-hyprland-monitor-watch hears it
# from logind's signals and wakes on nothing else. The watcher runs for real
# against stand-ins for Hyprland's event socket (socat), logind's signals
# (gdbus), Hyprland's monitor list (hyprctl) and the commands that would
# change a display; its waits are a fiftieth as long. Nothing here reaches
# Hyprland, logind or a display.
# Usage: tests/monitor-watch.sh [checkout]   (default: this checkout)
root=${1:-$(cd "$(dirname "$0")/.." && pwd)}
fails=0
ok() { echo "ok   $1"; }
bad() { echo "FAIL $1"; fails=1; }
check() {
  local name=$1 want=$2 got=$3
  if [[ $got == "$want" ]]; then ok "$name"; else bad "$name: got [$got], want [$want]"; fi
}

work=$(mktemp -d)
stubs=$work/bin
mkdir -p "$stubs"
mkdir -m 700 "$work/run"
unset WAYLAND_DISPLAY DISPLAY DBUS_SESSION_BUS_ADDRESS
export WORK=$work LOG=$work/log EVENTS=$work/events XDG_RUNTIME_DIR=$work/run
export DBUS_SYSTEM_BUS_ADDRESS=unix:path=$work/no-bus HYPRLAND_INSTANCE_SIGNATURE=test
export PATH="$stubs:$root/bin:/usr/bin:/bin" LANG=C.UTF-8 LC_ALL=C.UTF-8

stub() {
  cat >"$stubs/$1"
  chmod +x "$stubs/$1"
}

# Hyprland's events: the lines the test appends to $EVENTS.
stub socat <<'STUB'
#!/bin/bash
exec tail -n +1 -f "$EVENTS"
STUB
# logind's signals: each start reads a file of its own, which opens as the
# real monitor does, and the test appends the signals to it.
stub gdbus <<'STUB'
#!/bin/bash
n=$(find "$WORK" -maxdepth 1 -name 'logind.*' | wc -l)
file=$WORK/logind.$n
printf '%s\n' "Monitoring signals on object /org/freedesktop/login1 owned by org.freedesktop.login1" \
  "The name org.freedesktop.login1 is owned by :1.7" >"$file"
echo "gdbus $$ $file $*" >>"$LOG"
exec tail -n +1 -f "$file"
STUB
# The real setpriv, noted: the watcher and its gdbus end with their parent.
stub setpriv <<'STUB'
#!/bin/bash
echo "setpriv $*" >>"$LOG"
exec /usr/bin/setpriv "$@"
STUB
stub sleep <<'STUB'
#!/bin/bash
exec /usr/bin/sleep "$(awk -v s="$1" 'BEGIN { print s / 50 }')"
STUB
# $WORK/monitors is Hyprland's answer; with $WORK/hypr-down it gives none.
stub hyprctl <<'STUB'
#!/bin/bash
[[ -e $WORK/hypr-down ]] && exit 1
[[ $1 == monitors ]] && cat "$WORK/monitors"
exit 0
STUB
stub karchy-hw-laptop <<'STUB'
#!/bin/bash
[[ -e $WORK/laptop ]]
STUB
stub karchy-hw-external-monitors <<'STUB'
#!/bin/bash
[[ -e $WORK/plugged ]]
STUB
stub karchy-hyprland-monitor-clamshell <<'STUB'
#!/bin/bash
echo "clamshell" >>"$LOG"
STUB
stub karchy-system-lid-inhibit <<'STUB'
#!/bin/bash
echo "inhibit" >>"$LOG"
STUB
# No monitor is without a mode, so the reload loop ends at once.
stub karchy-hyprland-monitor-modeless <<'STUB'
#!/bin/bash
exit 1
STUB
for cmd in karchy-hyprland-monitor-main karchy-hyprland-reload-guard karchy-restart-hyprctl; do
  printf '#!/bin/bash\nexit 0\n' | stub "$cmd"
done

docked='[{"name":"eDP-1","disabled":false},{"name":"DP-1","disabled":false}]'
undocked='[{"name":"eDP-1","disabled":false}]'
desktop='[{"name":"DP-1","disabled":false},{"name":"FALLBACK","disabled":false}]'

watch_pid=""
start_watch() {
  : >"$LOG"
  : >"$EVENTS"
  rm -f "$work"/logind.*
  setsid "$root/bin/karchy-hyprland-monitor-watch" &
  watch_pid=$!
}
# The watcher is its own session, so this ends everything it started.
stop_watch() {
  [[ -n $watch_pid ]] || return 0
  kill -- "-$watch_pid" 2>/dev/null
  wait "$watch_pid" 2>/dev/null
  watch_pid=""
}
trap 'stop_watch; rm -rf "$work"' EXIT

syncs() { grep -c '^clamshell$' "$LOG"; }
gdbus_starts() { grep -c '^gdbus ' "$LOG"; }
gdbus_pid() { awk '/^gdbus / { pid = $2 } END { print pid }' "$LOG"; }
logind_file() { awk '/^gdbus / { file = $3 } END { print file }' "$LOG"; }
running() { [[ -n $1 ]] && kill -0 "$1" 2>/dev/null; }

# Wait up to ten seconds for a command to succeed.
wait_for() {
  local tries=0
  until "$@"; do
    (( ++tries > 100 )) && return 1
    /usr/bin/sleep 0.1
  done
}
synced() { (( $(syncs) >= $1 )); }
started() { (( $(gdbus_starts) >= $1 )); }
stopped() { ! running "$1"; }
# The count is reached, and stays there: nothing more syncs unasked.
settles() {
  wait_for synced "$2"
  /usr/bin/sleep 0.5
  check "$1" "$2" "$(syncs)"
}
logind() { printf '%s\n' "$1" >>"$(logind_file)"; }
hypr_event() { printf '%s\n' "$1" >>"$EVENTS"; }

lid() {
  echo "/org/freedesktop/login1: org.freedesktop.DBus.Properties.PropertiesChanged ('org.freedesktop.login1.Manager', {'LidClosed': <$1>}, @as [])"
}

echo "== a desktop, and a laptop without an external display, watch nothing"
rm -f "$work/laptop" "$work/plugged" "$work/hypr-down"
echo "$desktop" >"$work/monitors"
start_watch
settles "a desktop syncs at start and then rests" 4
check "a desktop starts no logind monitor" 0 "$(gdbus_starts)"
stop_watch

touch "$work/laptop"
echo "$undocked" >"$work/monitors"
start_watch
settles "an undocked laptop syncs at start and then rests" 4
check "an undocked laptop starts no logind monitor" 0 "$(gdbus_starts)"
stop_watch

echo "== a docked laptop hears the lid from logind"
touch "$work/plugged"
echo "$docked" >"$work/monitors"
start_watch
wait_for started 1
check "one logind monitor starts" 1 "$(gdbus_starts)"
check "it watches logind's object on the system bus" \
  "monitor --system --dest org.freedesktop.login1 --object-path /org/freedesktop/login1" \
  "$(awk '/^gdbus / { $1 = $2 = $3 = ""; sub(/^ +/, ""); print; exit }' "$LOG")"
check "the lid watcher ends with the watcher that started it" 1 \
  "$(grep -c '^setpriv --pdeathsig TERM .*karchy-hyprland-monitor-watch --lid-events$' "$LOG")"
check "gdbus ends with the lid watcher" 1 "$(grep -c '^setpriv --pdeathsig TERM gdbus monitor ' "$LOG")"
settles "with no signal nothing syncs after the start" 4
first=$(gdbus_pid)

logind "/org/freedesktop/login1: org.freedesktop.DBus.Properties.PropertiesChanged ('org.freedesktop.login1.Manager', {'IdleHint': <true>}, @as [])"
logind "/org/freedesktop/login1: org.freedesktop.login1.Manager.PrepareForSleep (true,)"
logind "/org/freedesktop/login1: org.freedesktop.login1.Manager.SessionNew ('3', objectpath '/org/freedesktop/login1/session/_33')"
settles "another property, going to sleep and a new session sync nothing" 4

logind "$(lid true)"
settles "the lid closing syncs" 7
logind "$(lid false)"
settles "the lid opening syncs" 10
logind "/org/freedesktop/login1: org.freedesktop.login1.Manager.PrepareForSleep (false,)"
settles "waking syncs" 13

logind "The name org.freedesktop.login1 does not have an owner"
logind "The name org.freedesktop.login1 is owned by :1.7"
settles "logind's name with the owner it had syncs nothing" 13
logind "The name org.freedesktop.login1 is owned by :1.99"
settles "a logind that started again syncs" 16

echo "== the monitor comes and goes"
echo "$undocked" >"$work/monitors"
hypr_event "monitorremoved>>DP-1"
wait_for stopped "$first"
if running "$first"; then bad "unplugging the display ends the logind monitor"; else ok "unplugging the display ends the logind monitor"; fi
settles "the unplug syncs as it did" 20
logind "$(lid true)"
settles "undocked, a lid signal reaches nobody" 20

echo "$docked" >"$work/monitors"
hypr_event "monitoraddedv2>>1,DP-1,A monitor"
wait_for started 2
check "plugging it in starts the logind monitor again" 2 "$(gdbus_starts)"
settles "the plug syncs as it did" 24
second=$(gdbus_pid)

touch "$work/hypr-down"
hypr_event "monitoradded>>DP-2"
settles "an event Hyprland cannot answer for syncs as it did" 28
check "the logind monitor is not started twice" 2 "$(gdbus_starts)"
if running "$second"; then ok "the logind monitor stays while Hyprland cannot say"; else bad "the logind monitor stays while Hyprland cannot say"; fi
logind "$(lid true)"
settles "and the lid still syncs" 31

rm -f "$work/hypr-down"
echo "$undocked" >"$work/monitors"
hypr_event "configreloaded>>"
wait_for stopped "$second"
if running "$second"; then bad "the reload asks again, and the logind monitor ends"; else ok "the reload asks again, and the logind monitor ends"; fi
stop_watch

echo "== Hyprland cannot say at the start"
touch "$work/hypr-down"
rm -f "$work/plugged"
start_watch
settles "the start syncs" 4
check "with no display plugged in, no logind monitor" 0 "$(gdbus_starts)"
rm -f "$work/hypr-down"
echo "$docked" >"$work/monitors"
hypr_event "configreloaded>>"
wait_for started 1
check "the reload asks again, and the logind monitor starts" 1 "$(gdbus_starts)"
hypr_event "configreloaded>>"
/usr/bin/sleep 0.5
check "a later reload starts no second one" 1 "$(gdbus_starts)"
stop_watch

touch "$work/hypr-down" "$work/plugged"
start_watch
wait_for started 1
check "with a display plugged in, the logind monitor starts" 1 "$(gdbus_starts)"
stop_watch

echo "== nothing outlives the watcher"
rm -f "$work/hypr-down"
echo "$docked" >"$work/monitors"
start_watch
wait_for started 1
settles "docked again" 4
pid=$(gdbus_pid)
kill -TERM "$watch_pid"
wait_for stopped "$pid"
if running "$pid"; then bad "the watcher asked to end takes gdbus with it"; else ok "the watcher asked to end takes gdbus with it"; fi
stop_watch

start_watch
wait_for started 1
settles "and again" 4
pid=$(gdbus_pid)
disown "$watch_pid"
kill -KILL "$watch_pid"
wait_for stopped "$pid"
if running "$pid"; then bad "the watcher killed takes gdbus with it"; else ok "the watcher killed takes gdbus with it"; fi
stop_watch

echo
if (( fails )); then
  echo "FAILED"
  exit 1
fi
echo "ALL PASS"
