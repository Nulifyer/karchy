#!/bin/bash
# karchy-disk-speedtest leaves nothing behind however it ends: its scratch
# files (1.25 GB of them) have no name from the moment they are open, so a run
# ended by SIGKILL, as the panel ends one when it is closed mid-test, frees
# them with its last process. The script runs for real against a stand-in dd
# that writes a few bytes, so the nameless files are really written and read.
# Needs a readable /sys/class/block/*/stat.
# Usage: tests/disk-speedtest.sh [checkout]   (default: this checkout)
root=${1:-$(cd "$(dirname "$0")/.." && pwd)}
fails=0
ok() { echo "ok   $1"; }
bad() { echo "FAIL $1"; fails=1; }
check() {
  local name=$1 want=$2 got=$3
  if [[ $got == "$want" ]]; then ok "$name"; else bad "$name: got [$got], want [$want]"; fi
}

work=$(mktemp -d)
pids=()
# shellcheck disable=SC2329 # run by the trap
cleanup() {
  local pid
  for pid in "${pids[@]}"; do
    pkill -KILL -P "$pid" 2>/dev/null
    kill -KILL "$pid" 2>/dev/null
  done
  rm -rf "$work"
}
trap cleanup EXIT
mkdir -p "$work/bin"
export KARCHY_PATH=$root
export PATH="$work/bin:$root/bin:/usr/bin:/bin" LANG=C.UTF-8 LC_ALL=C.UTF-8 LANGUAGE=en

out=$(karchy-disk-speedtest "$work/not-there" 2>&1); status=$?
check "a folder that is not there is refused" "2 Usage: karchy-disk-speedtest [target-dir]" "$status $out"

block_dev=
for stat_file in /sys/class/block/*/stat; do
  [[ -r $stat_file ]] || continue
  block_dev=${stat_file#/sys/class/block/}
  block_dev=${block_dev%/stat}
  break
done
if [[ -z $block_dev ]]; then
  echo "skip the rest: no readable /sys/class/block/*/stat"
  exit "$fails"
fi

stub() { cat >"$work/bin/$1" && chmod 755 "$work/bin/$1"; }
stub findmnt <<STUB
#!/bin/bash
echo "/dev/$block_dev"
STUB
stub df <<'STUB'
#!/bin/bash
echo Avail
echo 10000
STUB
stub lsblk <<'STUB'
#!/bin/bash
echo TestDisk
STUB
stub chattr <<'STUB'
#!/bin/bash
exit 0
STUB
# Writes real bytes where it is told to, so the nameless files are used for
# real, without filling a gigabyte. A write must not truncate: the scratch
# files are reopened by descriptor for every pass.
stub dd <<'STUB'
#!/bin/bash
in= out= notrunc=0
for arg in "$@"; do
  case $arg in
    if=*) in=${arg#if=} ;;
    of=*) out=${arg#of=} ;;
    conv=notrunc) notrunc=1 ;;
  esac
done
if [[ $out == /dev/null ]]; then
  cat "$in" >/dev/null 2>&1 || exit 1
  sleep 0.2
elif [[ $in == /dev/urandom ]]; then
  printf '%4096s' "" >"$out" || exit 1
else
  (( notrunc )) || exit 1
  cat "$in" >"$out" 2>/dev/null || exit 1
  sleep 0.2
fi
STUB

shm_files() { find /dev/shm -maxdepth 1 -type f -name 'karchy-disk-speedtest-*.src' 2>/dev/null | sort; }

# A run is ended in its read phase, while every scratch file is in use.
ended_by() { # <signal> <exit status expected>
  local sig=$1 want=$2 target=$work/target-$1 log=$work/out-$1 pid i status=0 before
  mkdir -p "$target"
  before=$(shm_files)

  karchy-disk-speedtest "$target" >"$log" 2>&1 &
  pid=$!
  pids+=("$pid")
  for (( i = 0; i < 80; i++ )); do
    grep -q '^read ' "$log" 2>/dev/null && break
    sleep 0.1
  done
  if ! grep -q '^read ' "$log" 2>/dev/null; then
    bad "SIG$sig: the run reaches its read phase: $(cat "$log")"
    return
  fi
  check "SIG$sig: while it runs, no scratch file has a name on the disk" "" "$(find "$target" -mindepth 1)"
  check "SIG$sig: while it runs, none has a name in shared memory" "$before" "$(shm_files)"

  kill "-$sig" "$pid" 2>/dev/null
  wait "$pid" 2>/dev/null || status=$?
  check "SIG$sig: exit $want" "$want" "$status"

  # A worker ends with its current pass once the script is gone.
  for (( i = 0; i < 30; i++ )); do
    pgrep -f "$target" >/dev/null 2>&1 || break
    sleep 0.1
  done
  check "SIG$sig: nothing left on the disk" "" "$(find "$target" -mindepth 1)"
  check "SIG$sig: nothing left in shared memory" "$before" "$(shm_files)"
}

ended_by TERM 143
ended_by KILL 137

# A whole run: both phases measured, nothing left.
mkdir -p "$work/whole"
out=$(timeout 60 karchy-disk-speedtest "$work/whole" 2>&1); status=$?
check "a whole run: exit 0" 0 "$status"
check "a whole run: names the disk" "disk TestDisk" "$(head -1 <<<"$out")"
check "a whole run: reads, then writes" "read write" "$(awk '{print $1}' <<<"$out" | grep -v disk | uniq | xargs)"
check "a whole run: nothing left on the disk" "" "$(find "$work/whole" -mindepth 1)"

(( fails == 0 )) && echo "disk-speedtest: all as expected"
exit "$fails"
