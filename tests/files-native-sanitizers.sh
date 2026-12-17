#!/bin/bash
# The GTK 3 modules (native/files/gtk3: karchy-file-chooser, D-209, and
# karchy-message-dialog, D-245) built with AddressSanitizer and
# UndefinedBehaviorSanitizer, then run through their tests
# (tests/files-native/gtk3-dialogs.py and tests/prompts/gtk3-messages.py),
# which feed them the answers the shell never sends: truncated JSON, 1 MB
# replies, a button that isn't a number, a picker that never takes the
# pick, a service that isn't there. A sanitizer's report fails the run.
# Built here with cc and pkg-config, without Qt; needs GTK 3, json-glib,
# broadwayd, dbus-run-session and PyGObject. Skips when one is missing.
# Usage: tests/files-native-sanitizers.sh
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)

missing=""
for tool in cc pkg-config broadwayd dbus-run-session python3; do
  command -v "$tool" >/dev/null || missing+=" $tool"
done
if [[ -z $missing ]]; then
  pkg-config --exists gtk+-3.0 json-glib-1.0 gio-unix-2.0 || missing+=" gtk3/json-glib headers"
  asan=$(cc -print-file-name=libasan.so)
  [[ $asan == /* && -e $asan ]] || missing+=" libasan"
  python3 -c 'import gi; gi.require_version("Gtk", "3.0"); from gi.repository import Gtk' 2>/dev/null || missing+=" PyGObject"
fi
if [[ -n $missing ]]; then
  echo "skip GTK 3 modules under ASan and UBSan: not installed:$missing"
  exit 0
fi

mkdir -p "$repo/out"
t=$(mktemp -d "$repo/out/files-native-sanitizers.XXXXXX")
# A socket's path holds 107 characters: broadwayd's goes in the system's
# temp folder, not under the checkout.
run_dir=$(mktemp -d "${TMPDIR:-/tmp}/ks.XXXXXX")
trap 'rm -rf "$run_dir"; [[ -n ${KEEP:-} ]] || rm -rf "$t"' EXIT
modules=$t/gtk-3.0/modules
mkdir -p "$modules"
read -ra flags <<<"$(pkg-config --cflags --libs gtk+-3.0 json-glib-1.0 gio-unix-2.0)"
for module in karchy-file-chooser karchy-message-dialog; do
  cc -std=c11 -shared -fPIC -fvisibility=hidden -g -O1 -fno-omit-frame-pointer -Wall -Wno-deprecated-declarations \
    -fsanitize=address,undefined -fno-sanitize-recover=undefined \
    -o "$modules/lib$module.so" "$repo/native/files/gtk3/$module.c" "${flags[@]}"
done

# Python isn't built with ASan: its runtime goes in first, for Python
# alone (GTK's image loaders, run in a sandbox, don't start with it).
# Leaks are GTK's and Python's own at exit, not looked for.
san=(LD_PRELOAD="$asan" ASAN_OPTIONS=detect_leaks=0:abort_on_error=1
  UBSAN_OPTIONS=print_stacktrace=1:halt_on_error=1
  python3 -u -c 'import os, runpy, sys; os.environ.pop("LD_PRELOAD"); sys.argv[:] = sys.argv[1:]; runpy.run_path(sys.argv[0], run_name="__main__")')
status=0
run() {  # name, then the command; its output in $t/<name>.log
  local log=$t/$1.log
  shift
  timeout 300 "$@" >"$log" 2>&1 || true
  if grep -q "ALL PASS" "$log" && ! grep -qE "ERROR: AddressSanitizer|runtime error:" "$log"; then
    echo "PASS $(grep -c '^PASS' "$log") checks under ASan and UBSan: $name"
  else
    echo "FAIL under ASan and UBSan: $name"
    grep -E "FAIL|ERROR: AddressSanitizer|runtime error:|^    #[0-9]" "$log" | head -40
    status=1
  fi
}

# broadwayd listens on a port of the whole computer (8080 + its display
# number), so a display number written here would be taken while another run
# of this test has it, in another checkout say: its windows would then go to
# that run's server, which ends under them. Each server gets a number that is
# free: broadwayd ends at once on one that is taken.
# shellcheck disable=SC2016 # for the inner shells
start_broadway='
start_broadway() {
  local n
  for n in $(shuf -i 100-900 -n 20); do
    broadwayd ":$n" >/dev/null 2>&1 & bp=$!
    sleep 0.5
    if kill -0 "$bp" 2>/dev/null; then
      export BROADWAY_DISPLAY=":$n"
      return 0
    fi
  done
  echo "FAIL no free broadway display"
  return 1
}'

name=karchy-file-chooser
# shellcheck disable=SC2016 # $1 to $4 are the inner shell's
run "$name" dbus-run-session -- bash -c "$start_broadway"'
  start_broadway || exit 1
  GDK_BACKEND=broadway GTK3_MODULES="$1/libkarchy-file-chooser.so" \
    env "${@:4}" "$2/tests/files-native/gtk3-dialogs.py" "$2/tests/files-native/gtk3-picker-stub.py" "$3"
  kill "$bp"' _ "$modules" "$repo" "$t/picker.log" "${san[@]}"

name=karchy-message-dialog
# shellcheck disable=SC2016 # $1 and $2 are the inner shell's
run "$name" env XDG_RUNTIME_DIR="$run_dir" bash -c "$start_broadway"'
  start_broadway || exit 1
  GDK_BACKEND=broadway GTK3_MODULES="$1/libkarchy-message-dialog.so" \
    env "${@:3}" "$2/tests/prompts/gtk3-messages.py"
  kill "$bp"' _ "$modules" "$repo" "${san[@]}"
exit "$status"
