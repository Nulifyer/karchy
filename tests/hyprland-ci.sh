#!/bin/bash
# packaging/ci/hyprland's offline parts (D-217, D-226): the line about
# CachyOS, against made-up package databases, compares sonames, series
# names, ranges and exact versions the way pacman does.
# Usage: tests/hyprland-ci.sh [repo root]
set -uo pipefail
root=$(realpath "${1:-.}")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
pass=0 failures=0
check() { if [[ $2 == "$3" ]]; then pass=$((pass + 1)); else failures=$((failures + 1)); echo "FAIL: $1: got [$2] want [$3]"; fi; }

# db FILE NAME@VERSION/FIELD=a,b;FIELD=c ... : a pacman database with one desc
# per package.
db() {
  local file=$1 dir entry name version fields field key values
  shift
  dir=$(mktemp -d -p "$tmp")
  for entry in "$@"; do
    name=${entry%%/*}
    fields=${entry#*/}
    [[ $entry == */* ]] || fields=""
    version=${name##*@}
    name=${name%@*}
    mkdir -p "$dir/$name-$version"
    {
      printf '%%NAME%%\n%s\n\n%%VERSION%%\n%s\n\n' "$name" "$version"
      IFS=';' read -ra field <<<"$fields"
      for f in "${field[@]}"; do
        key=${f%%=*} values=${f#*=}
        printf '%%%s%%\n%s\n\n' "$key" "${values//,/$'\n'}"
      done
    } >"$dir/$name-$version/desc"
  done
  tar -czf "$file" -C "$dir" .
}

mkdir -p "$tmp/repo" "$tmp/cachyos"
db "$tmp/repo/karchy.db.tar.gz" \
  "hyprland@0.57.2-101/DEPENDS=libhyprutils.so=13-64,lua55,glslang=1:1.4.363.0,libdrm>=2.4.134,libdrm<3,xcb-util-wm>=0.4.2,xcb-util-wm<0.5,cairo"
cachyos() {
  db "$tmp/cachyos/cachyos-core-v3.db" "$@"
  db "$tmp/cachyos/cachyos-extra-v3.db" "cairo@1.18.4-1.1"
  KARCHY_CACHYOS_DBS=$tmp/cachyos "$root/packaging/ci/hyprland" cachyos "$tmp/repo"
}
in_step="hyprutils@0.13.0-1.1/PROVIDES=libhyprutils.so=13-64 lua@5.5.1-1.1/PROVIDES=lua55 glslang@1:1.4.363.0-1.1 libdrm@2.4.134-1.1 xcb-util-wm@0.4.2-2.1"
# shellcheck disable=SC2086
check "in step" "$(cachyos $in_step)" "cachyos: has what karchy's Hyprland links"
# A newer libdrm and lua of the same series fit; CachyOS a pkgrel behind too.
check "newer in the series" "$(cachyos hyprutils@0.13.1-1.1/PROVIDES=libhyprutils.so=13-64 lua@5.5.2-1/PROVIDES=lua55 \
  glslang@1:1.4.363.0-2.1 libdrm@2.4.140-1.1 xcb-util-wm@0.4.9-1)" "cachyos: has what karchy's Hyprland links"
check "older than built" "$(cachyos hyprutils@0.13.0-1.1/PROVIDES=libhyprutils.so=13-64 lua@5.5.1-1.1/PROVIDES=lua55 \
  glslang@1:1.4.363.0-1.1 libdrm@2.4.133-1.1 xcb-util-wm@0.4.2-2.1)" \
  "cachyos: out of step with karchy's Hyprland: libdrm>=2.4.134 (CachyOS 2.4.133-1.1); its users wait until it catches up"
check "next series" "$(cachyos hyprutils@0.14.0-1/PROVIDES=libhyprutils.so=14-64 lua@5.6.0-1/PROVIDES=lua56 \
  glslang@1:1.4.370.0-1 libdrm@3.0.0-1 xcb-util-wm@0.5.0-1)" \
  "cachyos: out of step with karchy's Hyprland: libhyprutils.so=13-64, lua55, glslang=1:1.4.363.0 (CachyOS 1:1.4.370.0-1), libdrm<3 (CachyOS 3.0.0-1), xcb-util-wm<0.5 (CachyOS 0.5.0-1); its users wait until it catches up"
# Arch keeps the old series as its own package (lua55, as lua54 now).
check "series kept by another package" "$(cachyos hyprutils@0.13.0-1.1/PROVIDES=libhyprutils.so=13-64 lua@5.6.0-1/PROVIDES=lua56 \
  lua55@5.5.1-1 glslang@1:1.4.363.0-1.1 libdrm@2.4.134-1.1 xcb-util-wm@0.4.2-2.1)" "cachyos: has what karchy's Hyprland links"

# The version comparison agrees with pacman's own, where this machine has it.
if command -v vercmp >/dev/null; then
  cmp_py() {
    sed -n '/^def rpmvercmp/,/^needed = /p' "$root/packaging/ci/hyprland" | sed '$d' >"$tmp/vc.py"
    printf 'import re, sys\n%s\nprint(vercmp(sys.argv[1], sys.argv[2]))\n' "$(cat "$tmp/vc.py")" >"$tmp/vc2.py"
    python3 -I "$tmp/vc2.py" "$1" "$2"
  }
  for pair in "2.4.134-1.1 3" "5.5.9-1.1 5.6" "1:1.4.363.0-1 1:1.4.400" "1:1.4.363.0 1.5" "0.4.2-2 0.5" "1.0 1.0a" "1.0a 1.0" "2.4.134 2.4.134-1" "1.17.0-1 2" "5.5.1 5.5.1.1"; do
    read -r a b <<<"$pair"
    want=$(vercmp "$a" "$b")
    ((want > 0)) && want=1
    ((want < 0)) && want=-1
    check "vercmp $a $b" "$(cmp_py "$a" "$b")" "$want"
  done
fi

echo "hyprland-ci: $pass passed, $failures failed"
((failures == 0))
