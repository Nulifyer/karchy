#!/bin/bash
# karchy-brightness-display on a monitor driven over DDC/CI: changes made one
# after another all reach the monitor. Each change leaves a "save current
# settings" running for 3 seconds (karchy-brightness-display-ddc); it must not
# hold karchy-brightness-display's lock, which drops a change that overlaps
# another, or a slider's drag would only ever set its first level.
# Usage: tests/brightness-ddc.sh
#
# The real scripts run against a stand-in ddcutil that records what it is
# asked; nothing on the machine is touched.
# shellcheck disable=SC2016 # the quoted scripts are for the stand-ins
set -u
root=$(cd "$(dirname "$0")/.." && pwd)

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work"/{bin,run}
stub() { cat >"$work/bin/$1" && chmod 755 "$work/bin/$1"; }

# One monitor, DP-3 on bus 3, with a brightness from 0 to 100.
stub ddcutil <<'STUB'
#!/bin/bash
args=" $* "
level=$KARCHY_TEST_DIR/level
if [[ $args == *" detect "* ]]; then
  printf 'Display 1\n   I2C bus:  /dev/i2c-3\n   DRM connector:  card1-DP-3\n'
elif [[ $args == *" getvcp 10 "* ]]; then
  echo "VCP 10 C $(cat "$level" 2>/dev/null || echo 50) 100"
elif [[ $args =~ " setvcp 10 "([0-9]+) ]]; then
  echo "${BASH_REMATCH[1]}" >"$level"
  echo "set ${BASH_REMATCH[1]}" >>"$KARCHY_TEST_DIR/log"
elif [[ $args == *" scs "* ]]; then
  echo "save" >>"$KARCHY_TEST_DIR/log"
fi
exit 0
STUB
stub karchy-osd <<'STUB'
#!/bin/bash
exit 0
STUB
stub hyprctl <<'STUB'
#!/bin/bash
exit 0
STUB

export KARCHY_TEST_DIR=$work XDG_RUNTIME_DIR=$work/run KARCHY_PATH=$root
export PATH=$work/bin:$root/bin:/usr/bin

fails=0
is() {
  if [[ $2 == "$3" ]]; then echo "ok   $1"; else echo "FAIL $1: got [$2], want [$3]"; fails=1; fi
}

for percent in 40 41 42 43; do
  karchy-brightness-display --no-osd --monitor DP-3 "$percent%"
done
is "four levels in a row each reach the monitor" "$(tr '\n' ';' <"$work/log")" "set 40;set 41;set 42;set 43;"
is "the monitor reads back the last one" "$(karchy-brightness-display --monitor DP-3)" "43"

karchy-brightness-display --no-osd --monitor DP-3 +5%
is "a key step right after a change counts from it" "$(karchy-brightness-display --monitor DP-3)" "48"

# The save runs once the level has rested for 3 seconds, for the newest change.
deadline=$(( SECONDS + 6 ))
while (( SECONDS < deadline )) && ! grep -q save "$work/log"; do sleep 0.2; done
is "the monitor is told to save once, after the last change" "$(grep -c save "$work/log")" "1"

(( fails == 0 )) && echo "brightness-ddc: all as expected"
exit "$fails"
