#!/bin/bash
# karchy-hw-nvidia-stale: the loaded NVIDIA module against the libraries on
# disk, from stand-in files.
# Usage: tests/hw-nvidia-stale.sh [checkout]   (default: this checkout)
root=${1:-$(cd "$(dirname "$0")/.." && pwd)}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
fails=0
check() {
  local name=$1 want=$2
  KARCHY_NVIDIA_MODULE_VERSION_PATH=$tmp/version KARCHY_NVIDIA_LIB_PATH=$tmp/lib "$root/bin/karchy-hw-nvidia-stale"
  local got=$?
  if [[ $got == "$want" ]]; then echo "ok   $name"; else echo "FAIL $name: exit $got, want $want"; fails=1; fi
}
mkdir -p "$tmp/lib"
check "no NVIDIA module loaded" 1
echo 620.73.04 >"$tmp/version"
touch "$tmp/lib/libnvidia-glcore.so.620.73.04"
check "module and libraries match" 1
mv "$tmp/lib/libnvidia-glcore.so.620.73.04" "$tmp/lib/libnvidia-glcore.so.620.85.02"
check "the libraries were updated under the loaded module" 0
rm "$tmp/lib/libnvidia-glcore.so.620.85.02"
check "the libraries are gone" 0
: >"$tmp/version"
check "an empty version file" 1
exit "$fails"
