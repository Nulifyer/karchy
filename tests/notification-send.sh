#!/bin/bash
# karchy-notification-send and karchy-notifications-wait find the person's
# session bus when called from outside the session (over SSH, by a service
# acting for the person, through sudo -u), where the environment names none:
# the bus is found from the runtime folder, an address that is set but empty
# is taken away, and one that is given is left as it is.
# Stand-ins for busctl and gdbus record the environment they are given;
# nothing reaches a real bus.
# Usage: tests/notification-send.sh [repo root]
set -uo pipefail
root=$(realpath "${1:-.}")
pass=0 failures=0
check() { if [[ $2 == "$3" ]]; then pass=$((pass + 1)); else failures=$((failures + 1)); echo "FAIL: $1:"$'\n'"  got  [$2]"$'\n'"  want [$3]"; fi; }

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
fakes=$tmp/bin
mkdir -p "$fakes" "$tmp/empty"
for name in busctl gdbus; do
  cat >"$fakes/$name" <<'SH'
#!/bin/bash
printf '%s|%s\n' "${DBUS_SESSION_BUS_ADDRESS-unset}" "${XDG_RUNTIME_DIR-unset}" >"$SEEN"
echo "u 99"
SH
done
chmod +x "$fakes"/*
export SEEN=$tmp/seen PATH=$fakes:$root/bin:$PATH

# A runtime folder with a bus in it; its name has a comma, which an address
# put together by hand would have to escape.
run="$tmp/run,1000"
mkdir -p "$run"
python3 -c 'import socket, sys; socket.socket(socket.AF_UNIX).bind(sys.argv[1])' "$run/bus"

for helper in karchy-notification-send karchy-notifications-wait; do
  if [[ $helper == karchy-notification-send ]]; then args=("Hello"); else args=(1); fi
  seen() { rm -f "$SEEN"; env "$@" "$root/bin/$helper" "${args[@]}" >/dev/null; cat "$SEEN" 2>/dev/null; }

  check "$helper: an empty address is taken away, so the bus is found from the runtime folder" \
    "$(seen DBUS_SESSION_BUS_ADDRESS= XDG_RUNTIME_DIR="$run")" "unset|$run"
  check "$helper: no address: the runtime folder is kept" \
    "$(seen -u DBUS_SESSION_BUS_ADDRESS XDG_RUNTIME_DIR="$run")" "unset|$run"
  check "$helper: an address that is given is left as it is" \
    "$(seen DBUS_SESSION_BUS_ADDRESS=unix:path=/other/bus XDG_RUNTIME_DIR="$run")" "unix:path=/other/bus|$run"
  check "$helper: a runtime folder with no bus in it: nothing is changed" \
    "$(seen DBUS_SESSION_BUS_ADDRESS= XDG_RUNTIME_DIR="$tmp/empty")" "|$tmp/empty"
  if [[ -S /run/user/$UID/bus ]]; then
    check "$helper: neither is set: the person's runtime folder is named" \
      "$(seen -u DBUS_SESSION_BUS_ADDRESS -u XDG_RUNTIME_DIR)" "unset|/run/user/$UID"
  else
    echo "skip $helper: neither is set (this user has no bus at /run/user/$UID/bus)"
  fi
done

check "the id busctl answers with is printed for -p" "$(DBUS_SESSION_BUS_ADDRESS='' XDG_RUNTIME_DIR="$run" "$root/bin/karchy-notification-send" -p "Hello")" "99"

echo "notification-send: $pass passed, $failures failed"
((failures == 0))
