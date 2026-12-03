#!/bin/bash

# limine-brand's font size for the boot menu (D-271): doubled on a connected
# built-in panel (eDP) of 150 ppi or more below 2560x1440, and Limine's own
# size everywhere else, from made-up EDIDs in a stand-in /sys/class/drm.

set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
brand=$root/system/limine/limine-brand
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
failed=0

# edid <file> <width> <height> <width mm> <height mm> [<width cm> <height cm>] [bad]
# A 128-byte EDID base block with one detailed timing (the panel's own mode).
edid() {
  local file=$1 w=$2 h=$3 wmm=$4 hmm=$5 wcm=${6:-0} hcm=${7:-0} bad=${8:-}
  local -a b
  local i
  for ((i = 0; i < 128; i++)); do b[i]=0; done
  for i in 1 2 3 4 5 6; do b[i]=255; done
  [[ -z $bad ]] || b[1]=0
  b[21]=$wcm
  b[22]=$hcm
  b[54]=0x3a b[55]=0x2e
  b[56]=$((w & 255)) b[58]=$(((w >> 8) << 4))
  b[59]=$((h & 255)) b[61]=$(((h >> 8) << 4))
  b[66]=$((wmm & 255)) b[67]=$((hmm & 255)) b[68]=$((((wmm >> 8) << 4) | (hmm >> 8)))
  for i in "${b[@]}"; do printf '%b' "\\x$(printf %02x "$i")"; done >"$file"
}

# connector <machine> <name> <status> <edid args...>
connector() {
  local dir=$work/$1/card1-$2
  mkdir -p "$dir"
  echo "$3" >"$dir/status"
  shift 3
  edid "$dir/edid" "$@"
}

check() {
  local machine=$1 want=$2 got
  mkdir -p "$work/$machine"
  got=$(KARCHY_DRM_DIR=$work/$machine "$brand" font-scale)
  if [[ $got == "$want" ]]; then
    echo "ok   $machine: ${got:-Limine sets it}"
  else
    echo "FAIL $machine: got '${got}', want '${want}'"
    failed=1
  fi
}

connector framework13 eDP-1 connected 2256 1504 285 190
check framework13 2x2
connector framework13-2.8k eDP-1 connected 2880 1920 285 190
check framework13-2.8k ""
connector laptop14-1080p eDP-1 connected 1920 1080 309 174
check laptop14-1080p 2x2
connector laptop15-1080p eDP-1 connected 1920 1080 344 194
check laptop15-1080p ""
connector size-in-cm eDP-1 connected 2256 1504 0 0 29 19
check size-in-cm 2x2
connector aspect-only eDP-1 connected 1920 1080 16 9
check aspect-only ""
connector no-size eDP-1 connected 2256 1504 0 0
check no-size ""
connector bad-header eDP-1 connected 2256 1504 285 190 0 0 bad
check bad-header ""
connector lid-gone eDP-1 disconnected 2256 1504 285 190
check lid-gone ""
connector desktop DP-1 connected 3440 1440 800 335
connector desktop DP-3 connected 3840 1600 890 388
check desktop ""
connector dense-monitor DP-1 connected 1920 1080 309 174
check dense-monitor ""
connector docked-laptop DP-1 connected 2560 1440 597 336
connector docked-laptop eDP-1 connected 2256 1504 285 190
check docked-laptop 2x2
check nothing-connected ""

exit "$failed"
