#!/bin/bash
# How karchy-system gets to a restart, shut down or sign-out without wasted
# steps: every window is asked to close in one call to Hyprland
# (karchy-hyprland-window-close-all), and a message is looked up only when it
# is shown. Both scripts run for real against stand-ins for Hyprland, the
# shell and everything that would act: nothing here closes a window, shows
# anything or reaches systemd (the buses are pointed at nothing as well).
# Usage: tests/system-exit.sh [checkout]   (default: this checkout)
root=${1:-$(cd "$(dirname "$0")/.." && pwd)}
fails=0
ok() { echo "ok   $1"; }
bad() { echo "FAIL $1"; fails=1; }
check() {
  local name=$1 want=$2 got=$3
  if [[ $got == "$want" ]]; then ok "$name"; else bad "$name: got [$got], want [$want]"; fi
}

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
stubs=$work/bin
mkdir -p "$stubs" "$work/home"
mkdir -m 700 "$work/run"
unset WAYLAND_DISPLAY DISPLAY DBUS_SESSION_BUS_ADDRESS
export KARCHY_PATH=$root LOG=$work/log HOME=$work/home XDG_RUNTIME_DIR=$work/run
export XDG_STATE_HOME=$work/home/.local/state XDG_CONFIG_HOME=$work/home/.config
export DBUS_SYSTEM_BUS_ADDRESS=unix:path=$work/no-bus HYPRLAND_INSTANCE_SIGNATURE=test
export PATH="$stubs:$root/bin:/usr/bin:/bin" LANG=C.UTF-8 LC_ALL=C.UTF-8 LANGUAGE=en
: >"$LOG"

# Hyprland: $CLIENTS is its window list, $BATCH_REPLY what it answers a
# batch with (default: ok for each), $STILL_OPEN the list after a batch.
cat >"$stubs/hyprctl" <<'STUB'
#!/bin/bash
case $1 in
  clients)
    if [[ -e $LOG.batched && -n ${STILL_OPEN:-} ]]; then echo "$STILL_OPEN"; else echo "${CLIENTS:-[]}"; fi
    ;;
  --batch)
    echo "hyprctl $*" >>"$LOG"
    : >"$LOG.batched"
    [[ -n ${BATCH_FAILS:-} ]] && exit 1
    echo "${BATCH_REPLY:-ok}"
    ;;
  *) echo "hyprctl $*" >>"$LOG" ;;
esac
STUB
# What would act or show: noted, never done.
for cmd in systemctl uwsm loginctl busctl pkcheck karchy-osd karchy-notification-send karchy-state karchy-shell; do
  printf '#!/bin/bash\necho "%s $*" >>"$LOG"\n[[ -n ${FAIL:-} && %s == "$FAIL" ]] && exit 1\nexit 0\n' "$cmd" "$cmd" >"$stubs/$cmd"
done
cat >"$stubs/systemd-run" <<'STUB'
#!/bin/bash
echo "run: ${*: -1}" >>"$LOG"
STUB
# The inhibitor's command runs as it would under the real one.
cat >"$stubs/systemd-inhibit" <<'STUB'
#!/bin/bash
echo "inhibit" >>"$LOG"
while [[ ${1:-} == --* ]]; do shift; done
exec "$@"
STUB
printf '#!/bin/bash\nexit 1\n' >"$stubs/karchy-system-installing"
printf '#!/bin/bash\nexit 1\n' >"$stubs/karchy-system-signed-in"
printf '#!/bin/bash\necho "menu $1" >>"$LOG"\nexit 1\n' >"$stubs/karchy-menu-select"
# The catalog's own words, with each lookup noted.
cat >"$stubs/karchy-i18n" <<STUB
#!/bin/bash
echo "i18n \$*" >>"\$LOG"
exec "$root/bin/karchy-i18n" "\$@"
STUB
chmod +x "$stubs"/*

logged() { rm -f "$LOG.batched"; : >"$LOG"; "$@" >/dev/null 2>&1; echo "exit $?" >>"$LOG"; cat "$LOG"; }
close='hl.dsp.window.close({ window = "address:'

# --- every window in one call ---
three='[{"address":"0xabc","pid":0},{"address":"0xdef","pid":0},{"address":"0x123","pid":0}]'
check "three windows are asked to close in one call to Hyprland" \
  "hyprctl --batch dispatch ${close}0xabc\" }) ; dispatch ${close}0xdef\" }) ; dispatch ${close}0x123\" })
hyprctl dispatch o.workspaces.focus(1)
exit 0" "$(CLIENTS=$three logged karchy-hyprland-window-close-all)"
check "one window needs no batch" \
  "hyprctl dispatch ${close}0xabc\" })
hyprctl dispatch o.workspaces.focus(1)
exit 0" "$(CLIENTS='[{"address":"0xabc","pid":0}]' logged karchy-hyprland-window-close-all)"
check "no windows: nothing is asked" "hyprctl dispatch o.workspaces.focus(1)
exit 0" "$(logged karchy-hyprland-window-close-all)"
check "an address that is not one is left out" \
  "hyprctl dispatch ${close}0xabc\" })
hyprctl dispatch o.workspaces.focus(1)
exit 0" "$(CLIENTS='[{"address":"0xabc"},{"address":"0x1\" }) ; dispatch exec x"},{"address":""},{}]' logged karchy-hyprland-window-close-all)"

# A batch Hyprland did not take whole: what is still open is asked one at a
# time, and a window already gone is not asked again.
got=$(CLIENTS=$three BATCH_REPLY=$'ok\n\n\nInvalid dispatcher\n\n\nok' STILL_OPEN='[{"address":"0xdef"},{"address":"0x123"}]' logged karchy-hyprland-window-close-all | sed 1d)
check "a batch answered with an error: the windows still open are asked one at a time" \
  "hyprctl dispatch ${close}0xdef\" })
hyprctl dispatch ${close}0x123\" })
hyprctl dispatch o.workspaces.focus(1)
exit 0" "$got"
got=$(CLIENTS=$three BATCH_FAILS=1 STILL_OPEN=$three logged karchy-hyprland-window-close-all | sed 1d)
check "a batch that failed: every window is asked one at a time" \
  "hyprctl dispatch ${close}0xabc\" })
hyprctl dispatch ${close}0xdef\" })
hyprctl dispatch ${close}0x123\" })
hyprctl dispatch o.workspaces.focus(1)
exit 0" "$got"

# --wait still follows the apps, however many windows each has.
# pidwait follows them by number (--pid), which Arch's has and an older one
# (Ubuntu's, on a CI runner) reads as --pidfile and refuses.
if pidwait --help 2>&1 | grep -q -- '--pid '; then
  sleep 0.2 &
  first=$!
  sleep 0.4 &
  second=$!
  CLIENTS="[{\"address\":\"0xabc\",\"pid\":$first},{\"address\":\"0xdef\",\"pid\":$second},{\"address\":\"0x123\",\"pid\":$first}]" \
    timeout 3s karchy-hyprland-window-close-all --wait >/dev/null 2>&1
  status=$?
  if (( status == 0 )) && ! kill -0 "$first" 2>/dev/null && ! kill -0 "$second" 2>/dev/null; then
    ok "--wait returns once every app has exited"
  else
    bad "--wait returned $status with an app still running"
  fi
else
  echo "skip --wait with apps running: this pidwait has no --pid"
fi
wait 2>/dev/null
timeout 3s karchy-hyprland-window-close-all --wait >/dev/null 2>&1
check "--wait on an empty desktop returns at once" 0 "$?"

# --- messages are looked up when they are shown ---
lookups() { grep -c '^i18n ' <<<"$1"; }
got=$(logged karchy-system reboot)
check "asking for a restart looks up no message" "run: --execute
exit 0" "$got"
got=$(logged karchy-system reboot --execute)
check "a restart: the windows close, one message is looked up and shown, then systemd restarts" \
  "hyprctl dispatch o.workspaces.focus(1)
i18n system.rebooting
karchy-osd -i reboot -m Restarting -d 5000
karchy-state clear re*-required
systemctl reboot --no-wall
exit 0" "$got"
got=$(logged karchy-system shutdown --execute)
check "a shut down, through its inhibitor, looks up one message" "1 karchy-osd -i shutdown -m Shutting down -d 5000" \
  "$(lookups "$got") $(grep '^karchy-osd' <<<"$got")"
check "…and shuts down" "systemctl poweroff --no-wall" "$(grep '^systemctl' <<<"$got")"
got=$(logged karchy-system logout --execute)
check "signing out says so and leaves the restart marks" "karchy-osd -i logout -m Signing out -d 5000
uwsm stop
exit 0" "$(grep -v '^hyprctl\|^i18n' <<<"$got")"
got=$(logged karchy-system sleep --execute)
check "sleep closes nothing and looks up nothing" "systemctl sleep
exit 0" "$got"
got=$(logged karchy-system firmware-setup --available)
check "asking whether the firmware's settings can open looks up nothing" "busctl call org.freedesktop.login1 /org/freedesktop/login1 org.freedesktop.login1.Manager CanRebootToFirmwareSetup
exit 1" "$got"

# A failure is still said, in the action's own words.
got=$(FAIL=systemctl logged karchy-system reboot --execute)
check "a restart that fails says so" "karchy-notification-send -g system.power -u critical Restart failed Could not restart. Please try again.
exit 1" "$(tail -n 2 <<<"$got")"
got=$(FAIL=systemctl logged karchy-system shutdown --execute)
check "a shut down that fails says so" "karchy-notification-send -g system.power -u critical Shut down failed Could not shut down. Please try again." \
  "$(grep '^karchy-notification-send' <<<"$got")"
got=$(FAIL=systemctl logged karchy-system hibernate --execute)
check "a hibernate that fails says so" "karchy-notification-send -g system.power -u critical Hibernate failed Could not go to sleep. Please try again." \
  "$(grep '^karchy-notification-send' <<<"$got")"
got=$(FAIL=uwsm logged karchy-system logout --execute)
check "a sign-out that fails says so" "1" "$(grep -c '^karchy-notification-send -g system.power -u critical' <<<"$got")"

if (( fails )); then
  echo "system-exit: FAILED"
  exit 1
fi
echo "system-exit: ALL PASS"
