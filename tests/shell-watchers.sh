#!/bin/bash
# A shell that crashes or is killed stops none of the programs it started, so
# each watcher it keeps running for as long as it lives starts through
# setpriv --pdeathsig, which has the kernel end the watcher with the shell.
# This reads the shell's QML for every such watcher (inotifywait, pactl
# subscribe, wl-paste --watch, the monitor, watch and event commands, the log
# followers) and checks its command line, and checks on this machine that a
# program started that way ends with a killed parent.
# Needs setpriv (util-linux).
# Usage: tests/shell-watchers.sh [checkout]   (default: this checkout)
root=${1:-$(cd "$(dirname "$0")/.." && pwd)}
fails=0
ok() { echo "ok   $1"; }
bad() { echo "FAIL $1"; fails=1; }

# Every line of the shell that starts one of the watchers, comments apart.
found=0
while IFS=: read -r file number line; do
  found=$((found + 1))
  where="${file#"$root"/}:$number"
  # The command is an array over a few lines, or one line of a script: setpriv
  # is on the line itself or one of the three before it.
  context=$(sed -n "$(( number > 3 ? number - 3 : 1 )),${number}p" "$file")
  if grep -q -- '--pdeathsig' <<<"$context"; then
    ok "$where ends with the shell"
  else
    bad "$where starts a watcher that outlives a killed shell: ${line#"${line%%[![:space:]]*}"}"
  fi
done < <(grep -rnE '"inotifywait"|exec inotifywait|"pactl", *"subscribe"|wl-paste --watch|"(gsettings|gdbus|nmcli)", *"monitor"|"rfkill", *"event"|"karchy-[a-z-]+", *"watch"|"journalctl", .*"-f"|"logs", .*"--follow"' "$root/shell" --include='*.qml' \
  | grep -vE '^[^:]+:[0-9]+:[[:space:]]*(//|\*)' | grep -v 'pkill -f' | grep -v 'pgrep -f')
if (( found < 16 )); then
  bad "found $found watchers in the shell, expected the sixteen there are at least"
fi

# The kernel's part, as the shell uses it: the parent is killed, the watcher ends.
if command -v setpriv >/dev/null; then
  pid_file=$(mktemp)
  bash -c 'setpriv --pdeathsig TERM sleep 300 & echo $! >"$1"; exec sleep 300' watcher "$pid_file" &
  parent=$!
  for (( i = 0; i < 50; i++ )); do [[ -s $pid_file ]] && break; sleep 0.1; done
  child=$(<"$pid_file")
  kill -KILL "$parent" 2>/dev/null
  wait "$parent" 2>/dev/null
  for (( i = 0; i < 50; i++ )); do kill -0 "$child" 2>/dev/null || break; sleep 0.1; done
  if kill -0 "$child" 2>/dev/null; then
    bad "a watcher started through setpriv outlived its killed parent"
    kill "$child" 2>/dev/null
  else
    ok "a watcher started through setpriv ends with its killed parent"
  fi
  rm -f "$pid_file"
else
  echo "skip the kernel's part: no setpriv"
fi

(( fails == 0 )) && echo "shell-watchers: all as expected"
exit "$fails"
