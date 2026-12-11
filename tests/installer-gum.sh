#!/bin/bash
# The installer's questions from its own folder, as the ISO runs it
# (/usr/share/karchy-installer, packaging/iso/build's INSTALLER_PATHS): with
# no karchy command on PATH, karchy-gum still puts karchy's help line under a
# question, in words from the catalog, and prints no error.
# Usage: tests/installer-gum.sh [repo root]
set -uo pipefail
root=$(realpath "${1:-.}")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
pass=0 failures=0
check() { if [[ $2 == "$3" ]]; then pass=$((pass + 1)); else failures=$((failures + 1)); echo "FAIL: $1: got [$2] want [$3]"; fi; }

# The installer's folder, copied as the ISO's build copies it.
paths=$(sed -n 's/^INSTALLER_PATHS=(\(.*\))$/\1/p' "$root/packaging/iso/build")
[[ -n $paths ]] || { echo "FAIL: no INSTALLER_PATHS in packaging/iso/build"; exit 1; }
for path in $paths; do
  mkdir -p "$tmp/installer/$(dirname "$path")"
  cp -a "$root/$path" "$tmp/installer/$path"
done
# The live system's PATH: the system's programs but no karchy command (on a
# karchy computer, /usr/bin has them), and a gum that prints what it was
# given, one argument a line.
mkdir -p "$tmp/bin" "$tmp/home"
for program in /usr/bin/*; do
  [[ ${program##*/} == karchy* ]] || ln -s "$program" "$tmp/bin/"
done
rm -f "$tmp/bin/gum"
printf '#!/bin/bash\nprintf "%%s\\n" "$@"\n' >"$tmp/bin/gum"
chmod +x "$tmp/bin/gum"

out=$(env -i HOME="$tmp/home" PATH="$tmp/bin" \
  "$tmp/installer/bin/karchy-gum" choose --header "Keyboard layout" us de 2>"$tmp/err")
check "no error on the way" "$(cat "$tmp/err")" ""
want=$(jq -r '.["gum.chooseKeys"]' "$root/default/i18n/en/cli.json")
check "the catalog has the list's help line" "$([[ -n $want && $want != null ]] && echo yes)" yes
check "the help line is under the question, from the catalog" \
  "$(sed -n 4p <<<"$out" | sed 's/\x1b\[[0-9;]*m//g')" "$want"
out=$(env -i HOME="$tmp/home" PATH="$tmp/bin" \
  "$tmp/installer/bin/karchy-gum" confirm 2>"$tmp/err")
check "a yes/no without a question asks the catalog's" \
  "$(sed -n 2p <<<"$out")" "$(jq -r '.["gum.areYouSure"]' "$root/default/i18n/en/cli.json")"
check "...with no error" "$(cat "$tmp/err")" ""

echo "installer-gum: $pass passed, $failures failed"
((failures == 0))
