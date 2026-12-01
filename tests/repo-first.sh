#!/bin/bash
# system/pacman/karchy-repo-first (D-217): [karchy] moves before CachyOS's and
# Arch's repositories with its comment, everything else stays as it was, a
# second run changes nothing, and a file without [karchy] is left alone.
# Usage: tests/repo-first.sh [repo root]
set -uo pipefail
root=$(realpath "${1:-.}")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
pass=0 failures=0
check() { if [[ $2 == "$3" ]]; then pass=$((pass + 1)); else failures=$((failures + 1)); echo "FAIL: $1: got [$2] want [$3]"; fi; }
first() { "$root/system/pacman/karchy-repo-first" "$@"; }
sections() { grep -E '^\[' "$1" | paste -sd' ' -; }

# A machine's pacman.conf as the installer wrote it before D-217: Arch's,
# CachyOS's tuned repositories before [core], [omarchy] and [karchy] last.
conf=$tmp/pacman.conf
cat >"$conf" <<'EOF'
[options]
HoldPkg     = pacman glibc
Architecture = x86_64 x86_64_v3
ParallelDownloads = 10

[cachyos-v3]
Include = /etc/pacman.d/cachyos-v3-mirrorlist

[cachyos]
Include = /etc/pacman.d/cachyos-mirrorlist

[core]
Include = /etc/pacman.d/mirrorlist

[extra]
Include = /etc/pacman.d/mirrorlist

#[multilib]
#Include = /etc/pacman.d/mirrorlist

# karchy (D-03): Omarchy's repository, listed after Arch's.
[omarchy]
Server = https://pkgs.omarchy.org/stable/$arch

# karchy (D-51): karchy's own packages, built from Nulifyer/karchy.
[karchy]
SigLevel = Required DatabaseOptional
Include = /etc/pacman.d/karchy-server
EOF
before=$(grep -v '^\[karchy\]\|karchy-server\|^SigLevel\|^# karchy (D-51)' "$conf" | grep -v '^$' | sort)

first "$conf"
check "order" "$(sections "$conf")" "[options] [karchy] [cachyos-v3] [cachyos] [core] [extra] [omarchy]"
check "the section moved whole, with its comment" \
  "$(sed -n '/^# karchy (D-51)/,/^Include = \/etc\/pacman.d\/karchy-server/p' "$conf" | wc -l)" "4"
check "it sits right after [options]" "$(grep -B2 '^# karchy (D-51)' "$conf" | head -n1)" "ParallelDownloads = 10"
check "nothing else changed" "$(grep -v '^\[karchy\]\|karchy-server\|^SigLevel\|^# karchy (D-51)' "$conf" | grep -v '^$' | sort)" "$before"
if command -v pacman-conf >/dev/null; then
  sed 's|^Include = .*|Server = http://127.0.0.1/$repo|' "$conf" >"$tmp/served.conf"
  check "pacman reads it" "$(pacman-conf --config "$tmp/served.conf" --repo-list | paste -sd' ' -)" "karchy cachyos-v3 cachyos core extra omarchy"
fi

copy=$(cat "$conf")
first "$conf"
check "a second run changes nothing" "$(cat "$conf")" "$copy"

# The installer's order (D-217), and a file without [karchy].
printf '[options]\n\n[core]\nInclude = x\n' >"$tmp/plain.conf"
first "$tmp/plain.conf"
check "no [karchy]" "$(cat "$tmp/plain.conf")" $'[options]\n\n[core]\nInclude = x'
check "missing file" "$(first "$tmp/none.conf"; echo $?)" "0"

echo "repo-first: $pass passed, $failures failed"
((failures == 0))
