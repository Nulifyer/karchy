#!/bin/bash
# The computer migration back to the distribution's Hyprland (D-227), with a
# stand-in pacman and pacman-conf: karchy's own build (packaged by
# karchy-pkgs) is reinstalled from the first repository after [karchy] that
# has it, CachyOS's where CachyOS comes first, with hyprpm and the titlebars
# package in one transaction; a machine on another build is left alone.
# Usage: tests/hyprland-migration.sh [repo root]
set -uo pipefail
root=$(realpath "${1:-.}")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
pass=0 failures=0
check() { if [[ $2 == "$3" ]]; then pass=$((pass + 1)); else failures=$((failures + 1)); echo "FAIL: $1: got [$2] want [$3]"; fi; }

# Without its root check, as tests/restore-points.sh does.
sed '/^(( EUID == 0 ))/d' "$(ls "$root"/migrations/machine/*-hyprland-from-distribution.sh)" >"$tmp/migration.sh"
migration=$tmp/migration.sh
mkdir -p "$tmp/bin" "$tmp/sync"
# $tmp/installed: "name version packager"; $tmp/sync/<repo>: names it has;
# $tmp/repos: the repository order. -S records its targets.
cat >"$tmp/bin/pacman" <<'EOF'
#!/bin/bash
case $1 in
  -Qi) line=$(grep "^$2 " "$T/installed") || exit 1; echo "Name            : $2"; echo "Packager        : ${line#* * }" ;;
  -Q) line=$(grep "^$2 " "$T/installed") || exit 1; echo "${line% *}" ;;
  -Sl) [[ -f $T/sync/$2 ]] || exit 1; sed "s/^/$2 /; s/\$/ 1-1/" "$T/sync/$2" ;;
  -S) shift; echo "$*" >"$T/transaction" ;;
  *) exit 1 ;;
esac
EOF
# shellcheck disable=SC2016  # the stand-in's own text
printf '#!/bin/sh\ncat "$T/repos"\n' >"$tmp/bin/pacman-conf"
chmod +x "$tmp/bin"/*
export T=$tmp PATH=$tmp/bin:$PATH
run() { rm -f "$tmp/transaction"; bash -euo pipefail "$migration" 3>/dev/null 2>&1 | head -n 1; cat "$tmp/transaction" 2>/dev/null; }

karchy_build() {
  cat >"$tmp/installed" <<'EOF'
hyprland 0.57.2-102 karchy-pkgs <karchy-pkgs@users.noreply.github.com>
hyprpm 0.57.2-102 karchy-pkgs <karchy-pkgs@users.noreply.github.com>
karchy-hyprland-titlebars 0.4.0.karchy4-1 karchy-pkgs <karchy-pkgs@users.noreply.github.com>
EOF
}

# A CachyOS machine with [karchy] first (karchy-repo-first, D-217).
printf 'karchy\ncachyos-v3\ncachyos-extra-v3\ncachyos\ncore\nextra\nomarchy\n' >"$tmp/repos"
printf 'hyprland\nhyprpm\n' | tee "$tmp/sync/cachyos-extra-v3" "$tmp/sync/extra" "$tmp/sync/karchy" >/dev/null
: >"$tmp/sync/cachyos-v3"
karchy_build
check "CachyOS's build" "$(run | tail -n 1)" "--noconfirm -- cachyos-extra-v3/hyprland cachyos-extra-v3/hyprpm karchy-hyprland-titlebars"

# An Arch machine, [karchy] last.
printf 'core\nextra\nomarchy\nkarchy\n' >"$tmp/repos"
check "Arch's build" "$(run | tail -n 1)" "--noconfirm -- extra/hyprland extra/hyprpm karchy-hyprland-titlebars"

# No hyprpm installed.
sed -i '/^hyprpm /d' "$tmp/installed"
check "without hyprpm" "$(run | tail -n 1)" "--noconfirm -- extra/hyprland karchy-hyprland-titlebars"

# Already the distribution's build: nothing.
sed -i 's/^hyprland .*/hyprland 0.57.2-2 Caleb Maclennan <caleb@alerque.com>/' "$tmp/installed"
check "already the distribution's" "$(run)" "Hyprland is the distribution's build"

# No other repository has it: fails, and the next update tries again.
karchy_build
printf 'karchy\ncore\n' >"$tmp/repos"
: >"$tmp/sync/core"
check "nowhere else" "$(run)" "no repository other than [karchy] has hyprland"

echo "hyprland-migration: $pass passed, $failures failed"
((failures == 0))
