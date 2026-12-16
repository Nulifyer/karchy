#!/bin/bash
# tools/repo-collisions-check --sync on stand-in repository databases: a
# package elsewhere named as one of karchy's, or providing or replacing one,
# is reported, once, in the issue's words; an allowed pair and karchy's own
# provides are not. Needs bsdtar (libarchive). Usage: tests/repo-collisions.sh
set -u
root=$(cd "$(dirname "$0")/.." && pwd)
command -v bsdtar >/dev/null || { echo "repo-collisions: bsdtar is needed (libarchive)"; exit 2; }
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
# The tool reads its allow list beside itself: a copy of the tool, with one.
mkdir -p "$work/tree/tools" "$work/sync"
cp "$root/tools/repo-collisions-check" "$work/tree/tools/"
allow=$work/tree/tools/repo-collisions.allow
cp "$root/tools/repo-collisions.allow" "$allow"
check() { "$work/tree/tools/repo-collisions-check" --sync "$work/sync"; }

# db REPO PACKAGE[:FIELD=VALUE,...]...: a repository database with these
# packages, as pacman's sync folder holds it.
db() {
  local repo=$1 spec name field value dir
  shift
  dir=$work/db-$repo
  rm -rf "$dir"
  mkdir -p "$dir"
  for spec in "$@"; do
    name=${spec%%:*}
    mkdir -p "$dir/$name-1-1"
    {
      printf '%%FILENAME%%\n%s-1-1-x86_64.pkg.tar.zst\n\n%%NAME%%\n%s\n\n%%VERSION%%\n1-1\n\n' "$name" "$name"
      if [[ $spec == *:* ]]; then
        local IFS=,
        for field in ${spec#*:}; do
          value=${field#*=}
          printf '%%%s%%\n%s\n\n' "${field%%=*}" "$value"
        done
      fi
    } >"$dir/$name-1-1/desc"
  done
  (cd "$dir" && bsdtar -czf "$work/sync/$repo.db" -- *)
}

fails=0
is() { if [[ $2 == "$3" ]]; then echo "ok   $1"; else printf 'FAIL %s:\n--- got\n%s\n--- want\n%s\n' "$1" "$2" "$3"; fails=1; fi; }
report_end() {
  printf '%s\n' '' "What it means: a computer's next update can install that package instead of karchy's." \
    "What to do: rename karchy's package, or add an intended pair to tools/repo-collisions.allow with the reason."
}

db karchy karchy karchy-settings "karchy-bees:PROVIDES=bees=0.11" "karchy-podman:REPLACES=karchy-containers"
db extra bees firefox
db omarchy omasnap ttfx
out=$(check); code=$?
is "no collision: passes, and says so" "$code $out" "0 repo-collisions-check: no other repository has a package in place of karchy's"

db omarchy omasnap karchy-settings "evil:REPLACES=karchy" "shim:PROVIDES=karchy-settings>=2"
db cachyos-v3 "karchy-settings"
out=$(check); code=$?
is "a package named as karchy's, one that replaces one and one that provides one: each reported" "$code
$out" "1
- [cachyos-v3] has a package named karchy-settings, the same name as karchy's package.
- [omarchy] has evil, which replaces karchy's package karchy.
- [omarchy] has a package named karchy-settings, the same name as karchy's package.
- [omarchy] has shim, which provides karchy's package karchy-settings.
$(report_end)"
is "…in three lines past what was found" "$(grep -vc '^- ' <<<"$out")" 3

printf '%s\n' 'omarchy/shim karchy-settings -- a stand-in, meant to be' '  cachyos-v3/karchy-settings   karchy-settings -- the same package' >>"$allow"
out=$(check); code=$?
is "allowed pairs aren't reported, the others still are" "$code
$out" "1
- [omarchy] has evil, which replaces karchy's package karchy.
- [omarchy] has a package named karchy-settings, the same name as karchy's package.
$(report_end)"
is "…an allowed pair names its repository: the same package elsewhere is still reported" "$(grep -c 'karchy-settings, the same' <<<"$out")" 1

rm "$work/sync/karchy.db"
check >/dev/null 2>&1; is "no karchy database: it couldn't check" "$?" 2
"$work/tree/tools/repo-collisions-check" --bogus >/dev/null 2>&1; is "an unknown option: it couldn't check" "$?" 2

(( fails )) || echo "repo-collisions: all as expected"
exit "$fails"
