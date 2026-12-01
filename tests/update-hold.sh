#!/bin/bash
# karchy-update-hold (D-227) against a stand-in pacman that answers the way
# pacman does: a Hyprland newer than the titlebars' series is held with
# hyprpm, a library whose new soname came with it, and what needs those new
# versions; everything else updates. A failure that isn't about the
# titlebars' range holds nothing, also one about a library under Hyprland.
# Usage: tests/update-hold.sh [repo root]
set -uo pipefail
root=$(realpath "${1:-.}")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
pass=0 failures=0
check() { if [[ $2 == "$3" ]]; then pass=$((pass + 1)); else failures=$((failures + 1)); echo "FAIL: $1: got [$2] want [$3]"; fi; }

# The stand-in. $FAKE/installed is a name list; $FAKE/rules says how -Sup ends: each line
# "<names that must be held, comma-separated, or ->|<message or ok>", the
# first whose names are all in --ignore wins (lines in order of specificity).
mkdir -p "$tmp/bin"
cat >"$tmp/bin/pacman" <<'FAKE'
#!/bin/bash
ignore="" ask=""
args=("$@")
for ((i = 0; i < ${#args[@]}; i++)); do
  case ${args[i]} in
    --ignore) ignore=${args[i + 1]} ;;
    --ask) ask=${args[i + 1]} ;;
  esac
done
echo "$*" >>"$FAKE/calls"
case $1 in
  -Qq) grep -qxF -- "$2" "$FAKE/installed" && echo "$2" ;;
  -Sup)
    [[ $ask == 1 ]] || { echo "stand-in: -Sup without --ask 1" >&2; exit 9; }
    while IFS='|' read -r needs result; do
      ok=1
      if [[ $needs != - ]]; then
        IFS=, read -ra want <<<"$needs"
        for name in "${want[@]}"; do [[ ",$ignore," == *",$name,"* ]] || ok=0; done
      fi
      ((ok)) || continue
      if [[ $result == ok ]]; then echo "upgrades"; exit 0; fi
      printf 'error: failed to prepare transaction (could not satisfy dependencies)\n%b\n' "$result" >&2
      exit 1
    done <"$FAKE/rules"
    exit 1
    ;;
  *) exit 1 ;;
esac
FAKE
chmod +x "$tmp/bin/pacman"
export PACMAN=$tmp/bin/pacman FAKE=$tmp/fake
mkdir -p "$FAKE"
hold() { : >"$FAKE/calls"; "$root/bin/karchy-update-hold" --dbpath "$tmp/db" | paste -sd' ' -; }
range="breaks dependency 'hyprland<0.58' required by karchy-hyprland-titlebars"

printf 'hyprland\nhyprpm\nkarchy-hyprland-titlebars\nhyprlock\nhyprutils\nfirefox\n' >"$FAKE/installed"

# 1. Nothing wrong: nothing held, one question to pacman.
echo "-|ok" >"$FAKE/rules"
check "resolves" "$(hold)" ""
check "one -Sup" "$(grep -c -- '^-Sup' "$FAKE/calls")" "1"

# 2. Arch has Hyprland 0.58.0 and the titlebars support 0.57: Hyprland and
#    hyprpm stay; firefox's update goes on.
cat >"$FAKE/rules" <<EOF
hyprland,hyprpm|ok
-|:: installing hyprland (0.58.0-1) $range
EOF
check "a newer series" "$(hold)" "hyprland hyprpm"
check "asked with the hold" "$(tail -n 1 "$FAKE/calls" | grep -o -- '--ignore [^ ]*')" "--ignore hyprland,hyprpm"

# 3. The new series came with hyprutils' new soname, and Arch rebuilt
#    hyprlock against it: hyprutils would break the Hyprland that stays, and
#    hyprlock needs the new hyprutils. All four stay.
cat >"$FAKE/rules" <<EOF
hyprland,hyprpm,hyprutils,hyprlock|ok
hyprland,hyprpm,hyprutils|:: unable to satisfy dependency 'libhyprutils.so=14-64' required by hyprlock
hyprland,hyprpm|:: installing hyprutils (0.15.0-1) breaks dependency 'libhyprutils.so=13-64' required by hyprland
-|:: installing hyprland (0.58.0-1) $range
EOF
check "with its libraries" "$(hold)" "hyprland hyprlock hyprpm hyprutils"

# 4. A machine without hyprpm holds only Hyprland.
printf 'hyprland\nkarchy-hyprland-titlebars\nfirefox\n' >"$FAKE/installed"
cat >"$FAKE/rules" <<EOF
hyprland|ok
-|:: installing hyprland (0.58.0-1) $range
EOF
check "without hyprpm" "$(hold)" "hyprland"
printf 'hyprland\nhyprpm\nkarchy-hyprland-titlebars\nhyprlock\nhyprutils\nfirefox\n' >"$FAKE/installed"

# 5. A library moved under the same Hyprland (a repository behind another):
#    not the titlebars' to hold; pacman's message stays the update's.
echo "-|:: installing hyprutils (0.15.0-1) breaks dependency 'libhyprutils.so=13-64' required by hyprland" >"$FAKE/rules"
check "a library under Hyprland" "$(hold)" ""

# 6. A failure that isn't about Hyprland: nothing held.
echo "-|:: installing libfoo (2-1) breaks dependency 'libfoo.so=1-64' required by bar" >"$FAKE/rules"
check "not ours" "$(hold)" ""

# 7. Held what pacman named and it still fails: no hold either.
cat >"$FAKE/rules" <<EOF
hyprland,hyprpm|:: installing libfoo (2-1) breaks dependency 'libfoo.so=1-64' required by bar
-|:: installing hyprland (0.58.0-1) $range
EOF
check "doesn't resolve" "$(hold)" ""

# 8. Without the titlebars package: nothing to hold for.
printf 'hyprland\nhyprpm\n' >"$FAKE/installed"
echo "-|:: installing hyprland (0.58.0-1) $range" >"$FAKE/rules"
check "no titlebars" "$(hold)" ""

check "usage" "$("$root/bin/karchy-update-hold" 2>&1 >/dev/null; echo $?)" $'Usage: karchy-update-hold --dbpath <dir>\n2'

echo "update-hold: $pass passed, $failures failed"
((failures == 0))
