#!/bin/bash
# bees runs on AC power only (D-86): the udev rule runs bees-power when any
# supply that can feed the computer changes (Mains, and the USB or wireless
# supply some firmware reports a USB-C charger as), and bees-power starts or
# stops bees by what systemd says the power source is. The helper runs for
# real against stand-ins for systemctl and systemd-ac-power.
# Usage: tests/bees-power.sh [checkout]   (default: this checkout)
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
mkdir -p "$work/bin"
export STATE=$work PATH="$work/bin:/usr/bin:/bin"

# ENABLED=no: the person has deduplication off. ON_AC=no: running on battery.
cat >"$work/bin/systemctl" <<'STUB'
#!/bin/bash
if [[ " $* " == *" is-enabled "* ]]; then [[ ${ENABLED:-yes} == yes ]]; exit; fi
echo "$*" >>"$STATE/log"
STUB
cat >"$work/bin/systemd-ac-power" <<'STUB'
#!/bin/bash
[[ ${ON_AC:-yes} == yes ]]
STUB
chmod 755 "$work/bin/"*
helper=$root/system/laptop/bees-power
run() { : >"$STATE/log"; "$helper" "$@"; echo "$? $(cat "$STATE/log")"; }

check "the charger is in: bees starts" "0 --no-block start karchy-bees.service" "$(run sync)"
check "on battery: bees stops" "0 --no-block stop karchy-bees.service" "$(ON_AC=no run sync)"
check "deduplication off: nothing starts" "0 " "$(ENABLED=no run sync)"
check "deduplication off: nothing stops" "0 " "$(ENABLED=no ON_AC=no run sync)"
check "start and stop are still taken" "0 --no-block stop karchy-bees.service" "$(run stop)"
check "anything else is refused" "1 " "$(run restart)"

rule=$(grep -v '^#' "$root/system/laptop/90-karchy-bees-power.rules")
check "one rule" 1 "$(grep -c . <<<"$rule")"
for type in Mains USB 'USB_\*' Wireless; do
  check "the rule acts on a ${type//\\/} supply" 1 "$(grep -cE "ATTR\{type\}==\"([^\"]*\|)?$type(\|[^\"]*)?\"" <<<"$rule")"
done
check "the rule asks bees-power which source it is now" 1 "$(grep -c 'RUN+="/usr/lib/karchy/bees-power sync"' <<<"$rule")"

(( fails == 0 )) && echo "bees-power: all as expected"
exit "$fails"
