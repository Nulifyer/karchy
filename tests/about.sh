#!/bin/bash

# karchy-about's own rows (D-212): what Settings › About and karchy's
# fastfetch config ask it for, on a made-up computer. Usage: tests/about.sh

set -uo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export PATH=$repo/bin:$PATH
fails=0

check() {
  local what=$1 want=$2 got=$3
  if [[ $got == "$want" ]]; then return 0; fi
  echo "FAIL $what: wanted '$want', got '$got'"
  fails=$((fails + 1))
}

sys=$work/sys proc=$work/proc
mkdir -p "$sys/class/power_supply/BAT1" "$proc"
export KARCHY_ABOUT_SYS=$sys KARCHY_ABOUT_PROC=$proc KARCHY_ABOUT_RELEASE=$work/release \
  KARCHY_ABOUT_SERVER=$work/server KARCHY_ABOUT_THEME=$work/theme.name KARCHY_ABOUT_DF=$work/df \
  KARCHY_SURFACE_BATTERY_DIR=$work/surface

# Memory: what the kernel has, in binary units written GB (D-197).
printf 'MemTotal:       32188244 kB\nMemFree:  1 kB\n' >"$proc/meminfo"
check "memory" "30.7 GB" "$(karchy-about memory)"
: >"$proc/meminfo"
check "memory unknown" "" "$(karchy-about memory)"

# Storage: the system's disk, decimal units.
printf '#!/bin/bash\nprintf "      1B-blocks         Used\\n1000204886016 312000000000\\n"\n' >"$work/df"
chmod +x "$work/df"
check "storage" "1 TB (312 GB used)" "$(karchy-about storage)"
printf '#!/bin/bash\nexit 1\n' >"$work/df"
check "storage unknown" "" "$(karchy-about storage)"

# Battery: what it holds of what it held when new, and its cycles.
bat=$sys/class/power_supply/BAT1
echo 50600000 >"$bat/energy_full"; echo 55000000 >"$bat/energy_full_design"; echo 214 >"$bat/cycle_count"
check "battery" "92% of its original capacity, 214 cycles" "$(karchy-about battery)"
echo 1 >"$bat/cycle_count"
check "battery one cycle" "92% of its original capacity, 1 cycle" "$(karchy-about battery)"
# A battery that doesn't count its cycles says 0.
echo 0 >"$bat/cycle_count"
check "battery no cycles" "92% of its original capacity" "$(karchy-about battery)"
# The Surface Pro 11's embedded controller counts for a battery that says 0;
# a count of the battery's own stands, and a file that is no number is ignored.
mkdir -p "$KARCHY_SURFACE_BATTERY_DIR"
echo 148 >"$KARCHY_SURFACE_BATTERY_DIR/cycle-count"
check "battery cycles from the Surface's controller" "92% of its original capacity, 148 cycles" "$(karchy-about battery)"
echo 214 >"$bat/cycle_count"
check "the battery's own count stands" "92% of its original capacity, 214 cycles" "$(karchy-about battery)"
echo 0 >"$bat/cycle_count"; echo unknown >"$KARCHY_SURFACE_BATTERY_DIR/cycle-count"
check "a Surface count that is no number" "92% of its original capacity" "$(karchy-about battery)"
rm -r "$KARCHY_SURFACE_BATTERY_DIR"
# One that reports charge, not energy.
rm "$bat/energy_full" "$bat/energy_full_design"
echo 4000000 >"$bat/charge_full"; echo 4000000 >"$bat/charge_full_design"; echo 12 >"$bat/cycle_count"
check "battery by charge" "100% of its original capacity, 12 cycles" "$(karchy-about battery)"
# A desktop: no battery, no row.
rm -r "$bat"
check "no battery" "" "$(karchy-about battery)"

# The release and the channel this computer follows.
printf 'VERSION=0.1.1\nCOMMIT=a1b2c3d\n' >"$work/release"
printf '# channel=stable\nServer = https://example.invalid/repo-stable\n' >"$work/server"
check "karchy" "0.1.1 (stable channel)" "$(karchy-about karchy)"
check "notes of a release" "https://github.com/Nulifyer/karchy/releases/tag/v0.1.1" "$(karchy-about notes)"
rm "$work/server"
check "karchy without a channel" "0.1.1" "$(karchy-about karchy)"
printf 'VERSION=0.2.0\n' >"$work/release"
check "notes of a minor release" "https://github.com/Nulifyer/karchy/releases/tag/v0.2.0" "$(karchy-about notes)"
printf 'VERSION=0.2.0.r12.gabc1234\n' >"$work/release"
check "a nightly has no notes" "" "$(karchy-about notes)"
rm "$work/release"
check "a dev checkout" "unknown version" "$(karchy-about karchy)"
check "a dev checkout has no notes" "" "$(karchy-about notes)"

# The theme, named as the theme picker names it.
echo tokyo-night >"$work/theme.name"
check "theme" "Tokyo Night" "$(karchy-about theme)"
echo catppuccin-latte >"$work/theme.name"
check "theme of two words" "Catppuccin Latte" "$(karchy-about theme)"
rm "$work/theme.name"
check "no theme" "" "$(karchy-about theme)"

# The login shell with its version.
[[ $(karchy-about shell) =~ ^[a-z]+\ [0-9]+(\.[0-9]+)+$ ]] || { echo "FAIL shell: '$(karchy-about shell)'"; fails=$((fails + 1)); }

karchy-about nonsense >/dev/null 2>&1
check "an unknown request" "2" "$?"

if (( fails > 0 )); then echo "about: $fails failed"; exit 1; fi
echo "about: ok"
