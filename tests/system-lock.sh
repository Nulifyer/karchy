#!/bin/bash
# The lock scripts when the shell does not do its part (L1): karchy-system-lock
# confirms the shell took the lock, restarts a hung or absent shell once and
# asks again, and says so when the screen is still not locked; the lid close
# and the sleep lock use that result. The scripts run for real against stand-ins
# for the shell, its restart and everything that would act; the desktop's own
# shell is never reached.
# Usage: tests/system-lock.sh [checkout]   (default: this checkout)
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
mkdir -p "$work"/{bin,run,state}
export KARCHY_PATH=$root STATE=$work/state XDG_RUNTIME_DIR=$work/run
export PATH="$work/bin:$root/bin:/usr/bin:/bin" LANG=C.UTF-8 LC_ALL=C.UTF-8 LANGUAGE=en
export KARCHY_SHELL_IPC_TIMEOUT=0.3s KARCHY_LOCK_RETRY_SECONDS=1
unset WAYLAND_DISPLAY HYPRLAND_INSTANCE_SIGNATURE

stub() { cat >"$work/bin/$1" && chmod 755 "$work/bin/$1"; }

# The shell is up (answers), hung (never answers), down (not running) or has no
# lock screen configured (missing-pam), as $STATE/mode says. Every call is kept.
stub karchy-shell <<'STUB'
#!/bin/bash
echo "shell $*" >>"$STATE/log"
case $(cat "$STATE/mode") in
  up)
    case $2 in
      lock) echo ok ;;
      status) echo '{"secure":true,"requested":true}' ;;
    esac ;;
  missing-pam) echo missing-pam ;;
  down) echo "karchy-shell is not running" >&2; exit 1 ;;
  hung) exec sleep 30 ;;
esac
STUB
# A restart brings the shell to the mode $STATE/after says.
stub karchy-restart-shell <<'STUB'
#!/bin/bash
echo "restart" >>"$STATE/log"
cp "$STATE/after" "$STATE/mode"
STUB
stub logger <<'STUB'
#!/bin/bash
# The message is the last argument; the priority and tag are kept too.
args=("$@")
prio=; tag=
for ((i = 0; i < ${#args[@]}; i++)); do
  [[ ${args[i]} == -p ]] && prio=${args[i+1]}
  [[ ${args[i]} == -t ]] && tag=${args[i+1]}
done
echo "journal $tag $prio: ${args[-1]}" >>"$STATE/log"
[[ " $* " == *" -s "* ]] && echo "${args[-1]}" >&2
exit 0
STUB
# shellcheck disable=SC2016 # the quoted script is for the stand-in
for cmd in hyprctl karchy-notification-send karchy-hyprland-monitor-clamshell karchy-brightness-display; do
  printf '#!/bin/bash\necho "%s $*" >>"$STATE/log"\n' "$cmd" >"$work/bin/$cmd"
  chmod 755 "$work/bin/$cmd"
done

scenario() { # <mode> <mode after a restart>
  echo "$1" >"$STATE/mode"
  echo "$2" >"$STATE/after"
  : >"$STATE/log"
}
calls() { grep -c "^$1" "$STATE/log"; }

# --- karchy-system-lock ---
scenario up up
out=$(karchy-system-lock 2>&1); status=$?
check "the shell takes the lock: exit 0" 0 "$status"
check "the shell takes the lock: nothing printed" "" "$out"
check "the shell takes the lock: one call" 1 "$(calls "shell lock lock")"
check "the shell takes the lock: no restart" 0 "$(calls restart)"

scenario hung up
out=$(karchy-system-lock 2>&1); status=$?
check "a hung shell is restarted and asked again: exit 0" 0 "$status"
check "a hung shell is restarted once" 1 "$(calls restart)"
check "a hung shell is asked twice" 2 "$(calls "shell lock lock")"
check "a hung shell, then locked: nothing printed" "" "$out"

scenario down up
karchy-system-lock >/dev/null 2>&1; status=$?
check "a shell that is not running is restarted: exit 0" 0 "$status"
check "a shell that is not running is restarted once" 1 "$(calls restart)"

scenario hung hung
out=$(karchy-system-lock 2>&1 >/dev/null); status=$?
check "a shell hung twice: exit 1" 1 "$status"
check "a shell hung twice: one line on stderr" "The screen did not lock." "$out"
check "a shell hung twice: one restart only" 1 "$(calls restart)"
check "a shell hung twice: the journal has it" 1 "$(calls "journal karchy-system-lock user.err")"

scenario down down
out=$(karchy-system-lock 2>&1 >/dev/null); status=$?
check "no shell at all: exit 1" 1 "$status"
check "no shell at all: the message" "The screen did not lock." "$out"

# A fresh shell may refuse the lock until its lock plugin has loaded.
scenario hung up
cat >"$work/bin/karchy-restart-shell" <<'STUB'
#!/bin/bash
echo restart >>"$STATE/log"
echo missing-pam >"$STATE/mode"
(sleep 0.5; echo up >"$STATE/mode") &
STUB
karchy-system-lock >/dev/null 2>&1; status=$?
check "a fresh shell that is not ready yet is asked again: exit 0" 0 "$status"
stub karchy-restart-shell <<'STUB'
#!/bin/bash
echo "restart" >>"$STATE/log"
cp "$STATE/after" "$STATE/mode"
STUB

scenario missing-pam up
out=$(karchy-system-lock 2>&1 >/dev/null); status=$?
check "no lock screen configured: exit 1" 1 "$status"
check "no lock screen configured: says so" "No lock screen is set up." "$out"
check "no lock screen configured: no restart" 0 "$(calls restart)"

# --- the lock files: a link where one goes is not written through ---
# The runtime folder is the person's own, as a session's is.
chmod 700 "$work/run"
echo precious >"$work/victim"
ln -sf "$work/victim" "$work/run/karchy-lock-restart.lock"
scenario down up
karchy-system-lock >/dev/null 2>&1; status=$?
check "a link where the restart lock goes: still locks" "0 1" "$status $(calls restart)"
check "a link where the restart lock goes: the file it leads to is untouched" precious "$(cat "$work/victim")"
rm "$work/run/karchy-lock-restart.lock"

# 1Password is running: it is locked too, once at a time.
# shellcheck disable=SC2016 # the quoted scripts are for the stand-ins
printf '#!/bin/bash\n[[ $* == "-x 1password" ]]\n' >"$work/bin/pgrep"
# shellcheck disable=SC2016
printf '#!/bin/bash\necho "1password $*" >>"$STATE/log"\n' >"$work/bin/1password"
chmod 755 "$work/bin/pgrep" "$work/bin/1password"
wait_for_1password() {
  local i
  for (( i = 0; i < 50; i++ )); do
    grep -q '^1password' "$STATE/log" && return
    sleep 0.1
  done
}
scenario up up
karchy-system-lock >/dev/null 2>&1
wait_for_1password
check "1Password is locked with the screen" 1 "$(calls "1password --lock")"

ln -sf "$work/victim" "$work/run/karchy-1password-lock.lock"
scenario up up
karchy-system-lock >/dev/null 2>&1
wait_for_1password
check "a link where 1Password's lock goes: 1Password is still locked" 1 "$(calls "1password --lock")"
check "a link where 1Password's lock goes: the file it leads to is untouched" precious "$(cat "$work/victim")"
rm "$work/run/karchy-1password-lock.lock"

# No runtime folder at all: the locks go to a folder of the person's own.
scenario down up
env -u XDG_RUNTIME_DIR TMPDIR="$work" karchy-system-lock >/dev/null 2>&1; status=$?
wait_for_1password
check "no runtime folder: still locks" "0 1" "$status $(calls restart)"
check "no runtime folder: the locks are in the person's own folder" "karchy-1password-lock.lock karchy-lock-restart.lock" "$(find "$work/karchy-$EUID" -type f -printf '%f\n' 2>/dev/null | sort | xargs)"
check "no runtime folder: none in the shared temp folder" 0 "$(find "$work" -maxdepth 1 -name '*.lock' | wc -l)"
rm -f "$work/bin/pgrep" "$work/bin/1password"

# --- karchy-system-lid-close ---
printf '#!/bin/bash\nexit 0\n' >"$work/bin/karchy-hw-laptop-closed"
printf '#!/bin/bash\nexit 1\n' >"$work/bin/karchy-hw-external-monitors"
chmod 755 "$work/bin/karchy-hw-laptop-closed" "$work/bin/karchy-hw-external-monitors"

scenario up up
karchy-system-lid-close >/dev/null 2>&1; status=$?
check "lid close: locks" 1 "$(calls "shell lock lock")"
check "lid close: reconciles the displays" 1 "$(calls karchy-hyprland-monitor-clamshell)"
check "lid close: exit 0" 0 "$status"

scenario hung up
karchy-system-lid-close >/dev/null 2>&1; status=$?
check "lid close, hung shell: restarted and locked" 1 "$(calls restart)"
check "lid close, hung shell: nothing in the journal" 0 "$(calls "journal karchy-system-lid-close")"
check "lid close, hung shell: exit 0" 0 "$status"

scenario hung hung
karchy-system-lid-close >/dev/null 2>&1; status=$?
check "lid close, shell hung twice: the journal has it" 1 "$(calls "journal karchy-system-lid-close")"
check "lid close, shell hung twice: displays still reconciled" 1 "$(calls karchy-hyprland-monitor-clamshell)"
check "lid close, shell hung twice: exit 0" 0 "$status"

printf '#!/bin/bash\nexit 0\n' >"$work/bin/karchy-hw-external-monitors"
scenario hung hung
karchy-system-lid-close >/dev/null 2>&1
check "lid close with a monitor docked: no lock" 0 "$(calls shell)"
printf '#!/bin/bash\nexit 1\n' >"$work/bin/karchy-hw-external-monitors"

# --- karchy-system-lid-open ---
# The lock screen answers `lock wake` with ok while locked, else "unlocked".
stub karchy-shell <<'STUB'
#!/bin/bash
echo "shell $*" >>"$STATE/log"
case $(cat "$STATE/mode") in
  locked) echo ok ;;
  unlocked) echo unlocked ;;
  down) echo "karchy-shell is not running" >&2; exit 1 ;;
  hung) exec sleep 30 ;;
esac
STUB
stub karchy-system-wake <<'STUB'
#!/bin/bash
echo "karchy-system-wake $*" >>"$STATE/log"
STUB
printf '#!/bin/bash\nexit 1\n' >"$work/bin/karchy-hw-laptop-closed"

scenario locked locked
karchy-system-lid-open >/dev/null 2>&1; status=$?
check "lid open, locked: the lock screen is woken" 1 "$(calls "shell lock wake")"
check "lid open, locked: the lock screen turns the screen on itself" 0 "$(calls karchy-system-wake)"
check "lid open, locked: exit 0" 0 "$status"

scenario unlocked unlocked
karchy-system-lid-open >/dev/null 2>&1
check "lid open, unlocked: the screen is turned on" 1 "$(calls karchy-system-wake)"

scenario down down
karchy-system-lid-open >/dev/null 2>&1
check "lid open, no shell: the screen is turned on" 1 "$(calls karchy-system-wake)"

scenario hung hung
start=$SECONDS
karchy-system-lid-open >/dev/null 2>&1; status=$?
check "lid open, hung shell: the screen is turned on" 1 "$(calls karchy-system-wake)"
check "lid open, hung shell: within seconds" 1 "$(( SECONDS - start <= 4 ))"
check "lid open, hung shell: exit 0" 0 "$status"

# Hyprland can report the switch while the lid is still closed.
printf '#!/bin/bash\nexit 0\n' >"$work/bin/karchy-hw-laptop-closed"
scenario locked locked
karchy-system-lid-open >/dev/null 2>&1
check "lid open reported with the lid closed: the lock screen stays as it is" 0 "$(calls shell)"
check "lid open reported with the lid closed: the screen stays off" 0 "$(calls karchy-system-wake)"
check "lid open reported with the lid closed: displays reconciled" 1 "$(calls karchy-hyprland-monitor-clamshell)"

# The lid switch is bound to both commands.
check "the lid closing runs karchy-system-lid-close" 1 "$(grep -c '^o.bind("switch:on:Lid Switch", nil, "karchy-system-lid-close", { locked = true })$' "$root/karchy/hypr/bindings.lua")"
check "the lid opening runs karchy-system-lid-open" 1 "$(grep -c '^o.bind("switch:off:Lid Switch", nil, "karchy-system-lid-open", { locked = true })$' "$root/karchy/hypr/bindings.lua")"

# The shell's stand-in as it was, for the sleep lock.
stub karchy-shell <<'STUB'
#!/bin/bash
echo "shell $*" >>"$STATE/log"
case $(cat "$STATE/mode") in
  up)
    case $2 in
      lock) echo ok ;;
      status) echo '{"secure":true,"requested":true}' ;;
    esac ;;
  missing-pam) echo missing-pam ;;
  down) echo "karchy-shell is not running" >&2; exit 1 ;;
  hung) exec sleep 30 ;;
esac
STUB

# --- karchy-system-sleep-lock (a 6 s budget) ---
scenario up up
karchy-system-sleep-lock 6000 >/dev/null 2>&1; status=$?
check "sleep lock, secure shell: exit 0" 0 "$status"
check "sleep lock, secure shell: no restart" 0 "$(calls restart)"

scenario hung up
start=$SECONDS
karchy-system-sleep-lock 6000 >/dev/null 2>&1; status=$?
check "sleep lock, hung shell: restarted, then secure: exit 0" 0 "$status"
check "sleep lock, hung shell: one restart" 1 "$(calls restart)"
check "sleep lock, hung shell: within the budget" 1 "$(( SECONDS - start <= 6 ))"
check "sleep lock, hung shell: nothing reported" 0 "$(calls karchy-notification-send)"

scenario hung hung
start=$SECONDS
out=$(karchy-system-sleep-lock 6000 2>&1 >/dev/null); status=$?
check "sleep lock, shell hung twice: exit 1" 1 "$status"
check "sleep lock, shell hung twice: one restart only" 1 "$(calls restart)"
check "sleep lock, shell hung twice: ends within the budget" 1 "$(( SECONDS - start <= 8 ))"
check "sleep lock, shell hung twice: the person is told" 1 "$(calls karchy-notification-send)"
check "sleep lock, shell hung twice: the journal has it at crit" 1 "$(calls "journal karchy-system-sleep-lock user.crit")"
check "sleep lock, shell hung twice: stderr has it" 1 "$(grep -c 'suspending without a secure lock' <<<"$out")"

scenario missing-pam up
karchy-system-sleep-lock 6000 >/dev/null 2>&1; status=$?
check "sleep lock, no lock screen: exit 1" 1 "$status"
check "sleep lock, no lock screen: no restart" 0 "$(calls restart)"
check "sleep lock, no lock screen: the person is told" 1 "$(calls karchy-notification-send)"

# The wall clock stepped while the sleep lock waits (time sync, right after a
# boot or a resume): the wait is the budget all the same. The step is a
# stand-in for gettimeofday, which bash's EPOCHREALTIME reads: once
# $CLOCK_STEP_FLAG exists the wall clock reads $CLOCK_STEP_SECONDS off. The
# shell's stand-in makes the flag at the first lock request, and notes whether
# its own clock moved.
cat >"$work/clock-step.c" <<'C'
#define _GNU_SOURCE
#include <dlfcn.h>
#include <stdlib.h>
#include <sys/time.h>
#include <unistd.h>

int gettimeofday(struct timeval *tv, void *tz) {
  static int (*real)(struct timeval *, void *) = NULL;
  const char *flag = getenv("CLOCK_STEP_FLAG");
  const char *step = getenv("CLOCK_STEP_SECONDS");
  if (!real) real = dlsym(RTLD_NEXT, "gettimeofday");
  int r = real(tv, tz);
  if (r == 0 && tv && flag && step && access(flag, F_OK) == 0) tv->tv_sec += atol(step);
  return r;
}
C
uptime_ms() { local up; read -r up _ </proc/uptime; echo $((10#${up/./} * 10)); }
stub karchy-shell <<'STUB'
#!/bin/bash
echo "shell $*" >>"$STATE/log"
case $2 in
  lock)
    if [[ ! -e $CLOCK_STEP_FLAG ]]; then
      before=$EPOCHSECONDS
      : >"$CLOCK_STEP_FLAG"
      (( EPOCHSECONDS - before >= 5 || before - EPOCHSECONDS >= 5 )) && echo stepped >"$CLOCK_STEP_FLAG"
    fi
    echo ok ;;
  status) echo '{"secure":false,"requested":true}' ;;
esac
STUB
if cc -shared -fPIC -O2 "$work/clock-step.c" -o "$work/clock-step.so" -ldl 2>/dev/null &&
  [[ -z $(LD_PRELOAD="$work/clock-step.so" /usr/bin/true 2>&1) ]]; then
  stepped_wait() { # <seconds the wall clock steps by>: how long the sleep lock waited, in ms
    local start
    scenario up up
    rm -f "$STATE/step"
    start=$(uptime_ms)
    CLOCK_STEP_FLAG=$STATE/step CLOCK_STEP_SECONDS=$1 LD_PRELOAD=$work/clock-step.so \
      karchy-system-sleep-lock 1500 >/dev/null 2>&1
    status=$?
    waited=$(( $(uptime_ms) - start ))
  }
  stepped_wait 10
  check "sleep lock, the clock set forward: the stand-in moved the clock" stepped "$(cat "$STATE/step")"
  check "sleep lock, the clock set forward: exit 1" 1 "$status"
  check "sleep lock, the clock set forward: waits out its budget (${waited} ms of 1500)" 1 "$(( waited >= 1200 ))"
  stepped_wait -10
  check "sleep lock, the clock set back: the stand-in moved the clock" stepped "$(cat "$STATE/step")"
  check "sleep lock, the clock set back: ends within its budget (${waited} ms of 1500)" 1 "$(( waited <= 4000 ))"
else
  echo "skip the sleep lock with the clock stepped (no C compiler here, or its library does not load)"
fi

(( fails == 0 )) && echo "system-lock: all as expected"
exit "$fails"
