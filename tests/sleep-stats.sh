#!/bin/bash
# What a sleep took from the battery, and the battery's health: karchy-laptop's
# sleep hook (system/laptop/sleep-stats) run before and after made-up sleeps,
# and karchy-battery-status --shell reading what it wrote, for the power panel
# and Settings › Power. Both run for real against a made-up
# /sys/class/power_supply, /proc/uptime and the kernel's sleep counters, and a
# stand-in upower.
# Usage: tests/sleep-stats.sh [checkout]   (default: this checkout)
root=${1:-$(cd "$(dirname "$0")/.." && pwd)}
command -v jq >/dev/null || { echo "sleep-stats: jq is needed"; exit 2; }
fails=0
ok() { echo "ok   $1"; }
bad() { echo "FAIL $1"; fails=1; }
check() {
  local name=$1 want=$2 got=$3
  if [[ $got == "$want" ]]; then ok "$name"; else bad "$name: got [$got], want [$want]"; fi
}

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
supplies=$work/power bat=$work/power/BAT1
mkdir -p "$work/bin" "$bat" "$supplies/ACAD" "$work/suspend_stats" "$work/cpuidle"
echo Mains >"$supplies/ACAD/type"
echo 0 >"$supplies/ACAD/online"
echo Battery >"$bat/type"
echo 1 >"$bat/present"
echo Discharging >"$bat/status"

# One battery as upower prints it; the files beside it say the rest.
cat >"$work/bin/upower" <<'STUB'
#!/bin/bash
case $1 in
  -e) echo "/org/freedesktop/UPower/devices/battery_BAT1" ;;
  -i)
    cat <<INFO
  native-path:          BAT1
  power supply:         yes
  state:                discharging
  energy:               55.0 Wh
  energy-full:          $(cat "$UPOWER_DIR/full" 2>/dev/null || echo 63.5) Wh
$(cat "$UPOWER_DIR/extra" 2>/dev/null)
  energy-rate:          5.1 W
  percentage:           87%
INFO
    ;;
  *) exit 1 ;;
esac
STUB
chmod 755 "$work/bin/upower"

export PATH="$work/bin:$root/bin:/usr/bin:/bin" KARCHY_PATH=$root LANG=C.UTF-8 UPOWER_DIR=$work
export KARCHY_POWER_SUPPLY_PATH=$supplies KARCHY_SLEEP_RUN_DIR=$work/run KARCHY_SLEEP_STATE_DIR=$work/state
export KARCHY_SUSPEND_STATS_PATH=$work/suspend_stats KARCHY_CPUIDLE_PATH=$work/cpuidle
export KARCHY_MEM_SLEEP_PATH=$work/mem_sleep KARCHY_UPTIME_PATH=$work/uptime
export KARCHY_PMC_DEBUG_PATH=$work/no-pmc KARCHY_AMD_PMC_DEBUG_PATH=$work/no-amd-pmc
export KARCHY_CHARGE_LIMIT_RECORD=$work/no-charge-limit
hook=$root/system/laptop/sleep-stats
reading() { karchy-battery-status --shell | sed -n "s/^$1\t//p"; }
last() { sed -n "s/^$1\t//p" "$work/run/last-sleep" 2>/dev/null; }
# A sleep: the uptime, charge and counters before, then after.
sleeps() {
  local kind=$1 from=$2 to=$3 charge_from=$4 charge_to=$5
  echo "$from 0.00" >"$work/uptime"
  echo "$charge_from" >"$bat/charge_now"
  "$hook" pre "$kind"
  echo "$to 0.00" >"$work/uptime"
  echo "$charge_to" >"$bat/charge_now"
  "$hook" post "$kind"
}

# ---- battery health ----
echo "  energy-full-design:   72.6 Wh" >"$work/extra"
check "health: a full charge of what the battery held when new" "87%" "$(reading health)"
echo "  capacity:             91.4%" >"$work/extra"
check "health: UPower's own figure where it gives no design energy" "91%" "$(reading health)"
: >"$work/extra"
echo 4640000 >"$bat/charge_full"
echo 5000000 >"$bat/charge_full_design"
check "health: from the battery's own files otherwise" "93%" "$(reading health)"
echo 5800000 >"$bat/charge_full"
check "health: never over 100%" "100%" "$(reading health)"
rm "$bat/charge_full_design"
check "health: none without a design capacity" "" "$(reading health)"
echo 4640000 >"$bat/charge_full"
check "nothing about a sleep before one was measured" "" "$(karchy-battery-status --shell | grep '^sleep_')"

# ---- a sleep on battery ----
# A battery that counts charge: 4.64 Ah at a design voltage of 15.64 V.
echo "[s2idle] deep" >"$work/mem_sleep"
echo 15640000 >"$bat/voltage_min_design"
echo 17000000 >"$bat/voltage_now"
echo 10000000 >"$work/cpuidle/low_power_idle_system_residency_us"
# Two hours, 2% used, 95% of it in the hardware's low-power state.
echo 6840000000 >"$work/suspend_stats/last_hw_sleep"
sleeps suspend 1000.00 8200.00 4000000 3907200
check "the hook keeps how long the sleep was" "7200" "$(last duration_s)"
check "the hook keeps the kernel's sleep mode" "s2idle" "$(last mode)"
check "the hook leaves nothing of the sleep's start behind" "last-sleep" "$(cd "$work/run" && echo *)"
check "sleep: how long" "2h" "$(reading sleep_duration)"
check "sleep: what it used" "2.0%" "$(reading sleep_used)"
check "sleep: per hour" "1%" "$(reading sleep_per_hour)"
check "sleep: the draw, with two figures under a watt" "0.73W" "$(reading sleep_rate)"
check "sleep: the share in the hardware's low-power state" "95%" "$(reading sleep_hardware)"
# 3.9072 Ah at 15.64 V is 61.1 Wh; at 0.73 W that is 84 hours.
check "standby: the charge now at the sleep's draw" "3d 12h" "$(reading sleep_standby)"
check "the history has the sleep" "1" "$(wc -l <"$work/state/sleep-history.tsv")"

# A second battery counts towards the time asleep.
mkdir "$supplies/BAT2"
echo Battery >"$supplies/BAT2/type"
echo 61100000 >"$supplies/BAT2/energy_now"
echo 70000000 >"$supplies/BAT2/energy_full"
check "standby: every battery of the computer's counts" "6d 23h" "$(reading sleep_standby)"
echo Device >"$supplies/BAT2/scope"
check "standby: a mouse's battery doesn't" "3d 12h" "$(reading sleep_standby)"
rm -r "$supplies/BAT2"

# ---- what doesn't count as a sleep on battery ----
echo 1 >"$supplies/ACAD/online"
sleeps suspend 9000.00 12600.00 3907200 3907200
echo 0 >"$supplies/ACAD/online"
check "a sleep on the charger is kept as one" "1" "$(last ac_plugged)"
check "a sleep on the charger: the last one on battery still shows" "0.73W" "$(reading sleep_rate)"
sleeps suspend 13000.00 13120.00 3907200 3907000
check "a nap under five minutes has no rate" "" "$(last drain_w)"
check "a nap: the last measured sleep still shows" "2h" "$(reading sleep_duration)"
rm "$work/run/last-sleep"
check "after a restart the history answers" "0.73W" "$(reading sleep_rate)"
# A USB-C charger some firmware reports as a USB supply, with Mains offline.
mkdir "$supplies/usb"
echo USB >"$supplies/usb/type"
echo 1 >"$supplies/usb/online"
echo Charging >"$bat/status"
sleeps suspend 14000.00 17600.00 3907200 3950000
check "a USB-C charger is a charger" "1" "$(last ac_plugged)"
echo Discharging >"$bat/status"
sleeps suspend 18000.00 21600.00 3950000 3900000
check "a USB supply while the battery runs down is not" "0" "$(last ac_plugged)"
echo Device >"$supplies/usb/scope"
echo Unknown >"$bat/status"
sleeps suspend 22000.00 25600.00 3900000 3890000
check "nor is a connected device's own supply" "0" "$(last ac_plugged)"
rm -r "$supplies/usb"
echo Discharging >"$bat/status"

# History older than seven days says nothing about the battery now.
rm -f "$work/run/last-sleep"
printf '1000000\ts2idle\t7200\t0\t2.0\t1.40\t1.00\t0.70\t95\n' >"$work/state/sleep-history.tsv"
check "a sleep from weeks ago is not shown" "" "$(karchy-battery-status --shell | grep '^sleep_')"

# ---- the low-power share ----
# A sleep's start, and its end with the counters as they read then.
sleep_counted() {
  local from=$1 to=$2 hardware=$3 idle_from=$4 idle_to=$5
  echo "$from 0.00" >"$work/uptime"
  echo "$idle_from" >"$work/cpuidle/low_power_idle_system_residency_us"
  "$hook" pre suspend
  echo "$to 0.00" >"$work/uptime"
  echo "$hardware" >"$work/suspend_stats/last_hw_sleep"
  echo "$idle_to" >"$work/cpuidle/low_power_idle_system_residency_us"
  "$hook" post suspend
}
sleep_counted 30000.00 37200.00 0 10000000 10000000
check "a sleep that never reached the low-power state says so" "0" "$(last s0ix_pct)"
# Readings longer than the sleep itself are the counters', not this sleep's.
sleep_counted 38000.00 45200.00 523986009990 10000000 999999999999
check "readings longer than the sleep are dropped" "" "$(last s0ix_pct)"
# Past 71.6 minutes the 32-bit register has started again: two hours wholly in
# the low-power state read as 2905 s there, and whole in the 64-bit counter.
sleep_counted 46000.00 53200.00 2905032704 10000000 7210000000
check "a register that started again gives way to the 64-bit counter" "100" "$(last s0ix_pct)"
# Under 71.6 minutes it cannot have: its reading stands.
sleep_counted 54000.00 57600.00 1800000000 10000000 3610000000
check "a short sleep's reading stands" "50" "$(last s0ix_pct)"
# Deep sleep (S3) has no such state: no share for it.
echo "s2idle [deep]" >"$work/mem_sleep"
echo 6840000000 >"$work/suspend_stats/last_hw_sleep"
sleeps suspend 60000.00 67200.00 3700000 3690000
check "a deep sleep is named as one" "deep" "$(last mode)"
check "a deep sleep has no low-power share" "" "$(reading sleep_hardware)"
check "a deep sleep: a draw under a tenth of a watt still reads" "0.08W" "$(reading sleep_rate)"
sleeps hibernate 68000.00 75200.00 3690000 3689000
check "hibernation is named as one" "hibernate" "$(last mode)"

# ---- what the hook leaves alone ----
rm -rf "${work:?}/run" "${work:?}/state"
"$hook" post suspend
check "a wake with no sleep noted writes nothing" "" "$(ls "$work/run" "$work/state" 2>/dev/null)"
rm "$bat/charge_now"
"$hook" pre suspend
check "a battery that gives no energy: nothing noted" "" "$(ls "$work/run" 2>/dev/null)"
echo 3689000 >"$bat/charge_now"
for (( n = 0; n < 53; n++ )); do
  sleeps suspend "$(( 80000 + n * 1000 )).00" "$(( 80600 + n * 1000 )).00" 3689000 3688000
done
check "the history keeps the last 50 sleeps" "50" "$(wc -l <"$work/state/sleep-history.tsv")"
check "every file is whole and readable by everyone" "644 644" "$(stat -c %a "$work/run/last-sleep" "$work/state/sleep-history.tsv" | xargs)"

(( fails == 0 )) && echo "sleep-stats: all as expected"
exit "$fails"
