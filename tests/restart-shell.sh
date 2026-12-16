#!/bin/bash
# karchy-restart-shell and a shell that doesn't answer (L1): a hung or stopped
# shell can't take quickshell's own kill and would keep the fresh one from
# starting, so it is ended by signal, at once; a shell that answers is asked
# to leave as before. The script runs for real against stand-ins for
# quickshell's commands, Hyprland and the shell's IPC, and a stopped process
# named quickshell in the shell's place; the desktop's own shell is never
# reached.
# Usage: tests/restart-shell.sh [checkout]   (default: this checkout)
root=${1:-$(cd "$(dirname "$0")/.." && pwd)}
fails=0
ok() { echo "ok   $1"; }
bad() { echo "FAIL $1"; fails=1; }
check() {
  local name=$1 want=$2 got=$3
  if [[ $got == "$want" ]]; then ok "$name"; else bad "$name: got [$got], want [$want]"; fi
}

work=$(mktemp -d)
trap 'kill -KILL "${shell_pid:-}" 2>/dev/null; rm -rf "$work"' EXIT
mkdir -p "$work"/{bin,run,state,proc,karchy/shell}
: >"$work/karchy/shell/shell.qml"
export KARCHY_PATH=$work/karchy STATE=$work/state XDG_RUNTIME_DIR=$work/run
export PATH="$work/bin:$root/bin:/usr/bin:/bin" LANG=C.UTF-8 LC_ALL=C.UTF-8 LANGUAGE=en
export HYPRLAND_INSTANCE_SIGNATURE=test
unset WAYLAND_DISPLAY

stub() { cat >"$work/bin/$1" && chmod 755 "$work/bin/$1"; }

# The shell's place: a process whose name is quickshell, as the script checks
# before it signals a pid. A script of that name, waiting on a pipe nobody
# writes to: no program to copy (Ubuntu's sleep runs under its own name
# only) and no child left behind when it is ended.
mkfifo "$work/proc/never"
cat >"$work/proc/quickshell" <<'STUB'
#!/bin/bash
exec 9<>"${0%/*}/never"
while :; do read -r _ <&9; done
STUB
chmod 755 "$work/proc/quickshell"
old_shell() {  # stopped or running
  # Not this script's own child: bash would report its end among the results.
  ("$work/proc/quickshell" >/dev/null 2>&1 & echo $! >"$STATE/pid")
  shell_pid=$(cat "$STATE/pid")
  # Stopped only once it is that program: a stop before then would freeze
  # this script's own fork.
  local tries=0
  until [[ $(cat "/proc/$shell_pid/comm" 2>/dev/null) == quickshell ]]; do
    ((++tries < 100)) || { echo "FAIL the stand-in shell didn't start"; exit 1; }
    sleep 0.05
  done
  [[ $1 == running ]] || kill -STOP "$shell_pid"
  rm -f "$STATE/fresh"
  : >"$STATE/log"
}
alive() { kill -0 "$1" 2>/dev/null && [[ $(ps -o stat= -p "$1") != Z* ]]; }

# quickshell list: the old shell while its process lives, and Files' own
# process, which is not the shell's. quickshell kill: what a shell that
# answers does with it; a stopped one never answers.
stub quickshell <<'STUB'
#!/bin/bash
pid=$(cat "$STATE/pid")
live() { kill -0 "$pid" 2>/dev/null && [[ $(ps -o stat= -p "$pid") != Z* ]]; }
case $1 in
  list)
    shell=
    live && shell="{\"config_path\":\"$KARCHY_PATH/shell/shell.qml\",\"pid\":$pid},"
    echo "[$shell{\"config_path\":\"$KARCHY_PATH/shell/files.qml\",\"pid\":$$}]"
    ;;
  kill)
    echo "asked to leave" >>"$STATE/log"
    live || exit 1
    [[ $(ps -o stat= -p "$pid") == T* ]] && exec sleep 60
    kill -TERM "$pid"
    while live; do sleep 0.05; done
    echo "left when asked" >>"$STATE/log"
    ;;
esac
STUB
# The shell answers when it runs and isn't stopped: the old one, or the fresh
# one Hyprland started.
stub karchy-shell <<'STUB'
#!/bin/bash
pid=$(cat "$STATE/pid")
if [[ -e $STATE/fresh ]]; then
  [[ $2 == openWindows ]] && echo '[]'
  exit 0
fi
if kill -0 "$pid" 2>/dev/null && [[ $(ps -o stat= -p "$pid") == S* ]]; then
  [[ $2 == openWindows ]] && echo '[]'
  exit 0
fi
# No answer within the caller's bound, as the real command says it.
sleep "${KARCHY_SHELL_IPC_TIMEOUT%s}"
echo "karchy-shell is not responding" >&2
exit 1
STUB
stub hyprctl <<'STUB'
#!/bin/bash
if [[ $1 == dispatch ]]; then
  pid=$(cat "$STATE/pid")
  if kill -0 "$pid" 2>/dev/null && [[ $(ps -o stat= -p "$pid") != Z* ]]; then
    echo "started beside the old shell" >>"$STATE/log"
  else
    echo "started" >>"$STATE/log"
    : >"$STATE/fresh"
  fi
fi
STUB
stub karchy-hyprland-session-locked <<'STUB'
#!/bin/bash
exit 1
STUB
stub systemctl <<'STUB'
#!/bin/bash
exit 0
STUB
stub busctl <<'STUB'
#!/bin/bash
echo "b false"
STUB
stub karchy-i18n <<'STUB'
#!/bin/bash
printf '%s' "$1"
STUB

old_shell stopped
start=$SECONDS
karchy-restart-shell >/dev/null 2>&1; status=$?
took=$((SECONDS - start))
check "a stopped shell: the restart succeeds" 0 "$status"
if alive "$shell_pid"; then
  bad "a stopped shell: it is ended"
  kill -KILL "$shell_pid"
else
  ok "a stopped shell: it is ended"
fi
check "a stopped shell: the fresh shell starts once the old one is gone" "started" "$(grep started "$STATE/log")"
if ((took <= 15)); then ok "a stopped shell: within 15 s"; else bad "a stopped shell: took $took s"; fi

old_shell running
karchy-restart-shell >/dev/null 2>&1; status=$?
alive "$shell_pid" && kill -KILL "$shell_pid"
check "a shell that answers: the restart succeeds" 0 "$status"
check "a shell that answers: it is asked to leave, and leaves by itself" 1 "$(grep -c 'left when asked' "$STATE/log")"
check "a shell that answers: the fresh shell starts once the old one is gone" "started" "$(grep started "$STATE/log")"

(( fails == 0 )) && echo "restart-shell: all as expected"
exit "$fails"
