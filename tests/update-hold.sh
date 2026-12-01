#!/bin/bash
# karchy-update-hold (D-217) against a stand-in pacman that answers the way
# pacman does: an upgrade that would break karchy's Hyprland is held with the
# library that moved (a new soname, a version past a range, a series name no
# longer provided) and what was rebuilt against it, karchy's newer Hyprland
# waits with the plugin when the repositories lack what it needs, and a
# failure that has nothing to do with Hyprland holds nothing.
# Usage: tests/update-hold.sh [repo root]
set -uo pipefail
root=$(realpath "${1:-.}")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
pass=0 failures=0
check() { if [[ $2 == "$3" ]]; then pass=$((pass + 1)); else failures=$((failures + 1)); echo "FAIL: $1: got [$2] want [$3]"; fi; }

# The stand-in. $FAKE/installed, $FAKE/karchy (what [karchy] carries) and
# $FAKE/upgrades are name lists; $FAKE/rules says how -Sup ends: each line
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
  -Slq) cat "$FAKE/karchy" ;;
  -Qq) grep -qxF -- "$2" "$FAKE/installed" && echo "$2" ;;
  -Quq) cat "$FAKE/upgrades" ;;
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

printf 'hyprland\nkarchy-hyprland-titlebars\nhyprlock\nhyprutils\nfirefox\n' >"$FAKE/installed"
printf 'hyprland\nhyprpm\nkarchy-hyprland-titlebars\nkarchy\n' >"$FAKE/karchy"

# 1. Nothing wrong: nothing held, one question to pacman.
: >"$FAKE/upgrades"
echo "-|ok" >"$FAKE/rules"
check "resolves" "$(hold)" ""
check "one -Sup" "$(grep -c -- '^-Sup' "$FAKE/calls")" "1"

# 2. Arch moved hyprutils to a new soname and rebuilt hyprlock against it;
#    karchy's rebuild isn't out yet. Held: hyprutils, then hyprlock, which
#    now can't get the new one. firefox's update goes on.
cat >"$FAKE/rules" <<'EOF'
hyprutils,hyprlock|ok
hyprutils|:: unable to satisfy dependency 'libhyprutils.so=14-64' required by hyprlock
-|:: installing hyprutils (0.15.0-1) breaks dependency 'libhyprutils.so=13-64' required by hyprland
EOF
check "library moved on" "$(hold)" "hyprlock hyprutils"
check "asked with the hold" "$(tail -n 1 "$FAKE/calls" | grep -o -- '--ignore [^ ]*')" "--ignore hyprlock,hyprutils"

# 3. The same through the plugin (its own link to the library).
cat >"$FAKE/rules" <<'EOF'
hyprgraphics|ok
-|:: installing hyprgraphics (0.8.0-1) breaks dependency 'libhyprgraphics.so=6-64' required by karchy-hyprland-titlebars
EOF
check "through the plugin" "$(hold)" "hyprgraphics"

# 3b. A library depended on by a range (D-226): pacman words a version past
#     the range the same way, so libdrm 3 is held like a moved soname.
cat >"$FAKE/rules" <<'RULES'
libdrm|ok
-|:: installing libdrm (3.0.0-1) breaks dependency 'libdrm<3' required by hyprland
RULES
check "outside a range" "$(hold)" "libdrm"

# 3c. lua's next series no longer provides the series name Hyprland needs;
#     haproxy, rebuilt against it, waits too.
cat >"$FAKE/rules" <<'RULES'
lua,haproxy|ok
lua|:: unable to satisfy dependency 'lua56' required by haproxy
-|:: installing lua (5.6.0-1) breaks dependency 'lua55' required by hyprland
RULES
check "a new series" "$(hold)" "haproxy lua"

# 4. karchy published a Hyprland rebuilt for Arch's new hyprutils, but this
#    machine's CachyOS repositories are a day behind: pulling Arch's hyprutils
#    would break CachyOS's hyprlock. karchy's Hyprland and its plugin wait.
printf 'hyprland\nkarchy-hyprland-titlebars\n' >"$FAKE/upgrades"
cat >"$FAKE/rules" <<'EOF'
hyprland,karchy-hyprland-titlebars|ok
-|:: installing hyprutils (0.15.0-1) breaks dependency 'libhyprutils.so=13-64' required by hyprlock
EOF
check "karchy ahead of CachyOS" "$(hold)" "hyprland karchy-hyprland-titlebars"

# 5. Nothing provides what karchy's new build needs.
cat >"$FAKE/rules" <<'EOF'
hyprland,karchy-hyprland-titlebars|ok
-|:: unable to satisfy dependency 'libhyprutils.so=14-64' required by hyprland
EOF
check "not available yet" "$(hold)" "hyprland karchy-hyprland-titlebars"

# 6. A failure that isn't about Hyprland: nothing held, pacman's message stays
#    the update's.
: >"$FAKE/upgrades"
echo "-|:: installing libfoo (2-1) breaks dependency 'libfoo.so=1-64' required by bar" >"$FAKE/rules"
check "not ours" "$(hold)" ""
#    ... also while karchy has a new Hyprland: holding it doesn't help, so no hold.
printf 'hyprland\nkarchy-hyprland-titlebars\n' >"$FAKE/upgrades"
check "not ours, with a Hyprland upgrade" "$(hold)" ""

# 7. Held what pacman named and it still fails: no hold either.
: >"$FAKE/upgrades"
cat >"$FAKE/rules" <<'EOF'
hyprutils|:: installing hyprutils (0.15.0-1) breaks dependency 'libhyprutils.so=13-64' required by hyprland
-|:: installing hyprutils (0.15.0-1) breaks dependency 'libhyprutils.so=13-64' required by hyprland
EOF
check "doesn't resolve" "$(hold)" ""

# 8. A machine on another Hyprland ([karchy] without it, or not installed).
printf 'karchy\n' >"$FAKE/karchy"
echo "-|:: installing hyprutils (0.15.0-1) breaks dependency 'libhyprutils.so=13-64' required by hyprland" >"$FAKE/rules"
check "not karchy's Hyprland" "$(hold)" ""

check "usage" "$("$root/bin/karchy-update-hold" 2>&1 >/dev/null; echo $?)" $'Usage: karchy-update-hold --dbpath <dir>\n2'

echo "update-hold: $pass passed, $failures failed"
((failures == 0))
