#!/bin/bash
# The computer's migration that moves [karchy] above [omarchy] in
# /etc/pacman.conf, run on made-up copies of the file: the migration with
# its file's path pointed at the copy, as the person running the test.
# Needs pacman-conf (pacman). Usage: tests/repo-order-migration.sh
set -u
root=$(cd "$(dirname "$0")/.." && pwd)
command -v pacman-conf >/dev/null || { echo "repo-order-migration: pacman-conf is needed (pacman)"; exit 2; }
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
conf=$work/etc/pacman.conf
mkdir -p "$work/etc"
migration=$(ls "$root"/migrations/machine/*-karchy-repo-before-omarchy.sh)
grep -qx 'conf=/etc/pacman.conf' "$migration" || { echo "FAIL the migration names its file on a line of its own"; exit 1; }
sed "s|^conf=/etc/pacman.conf\$|conf=$conf|" "$migration" >"$work/migration.sh"
migrate() { bash -euo pipefail "$work/migration.sh" </dev/null 2>"$work/said"; }

fails=0
is() { if [[ $2 == "$3" ]]; then echo "ok   $1"; else printf 'FAIL %s:\n--- got\n%s\n--- want\n%s\n' "$1" "$2" "$3"; fails=1; fi; }
repos() { pacman-conf --config "$conf" --repo-list | tr '\n' ' '; }
said() { tail -n 1 "$work/said"; }
# Byte for byte, with coreutils only (Arch's container has no cmp).
same() { [[ $(sha256sum <"$1") == "$(sha256sum <"$2")" ]]; }
leftovers() { find "$work/etc" -name 'pacman.conf.karchy-*' | wc -l; }

options='[options]
Architecture = auto
SigLevel = Required DatabaseOptional'

# As karchy's installer wrote it until now: [omarchy] and then [karchy] at the end.
old="$options

[core]
Server = https://mirror.example/\$repo/os/\$arch

[extra]
Server = https://mirror.example/\$repo/os/\$arch

# An example of a custom package repository.
#[custom]
#Server = file:///home/custompkgs

# karchy (D-03): Omarchy's repository, listed after Arch's; used for the
# Omarchy apps karchy picks (Omasnap, omacalc, LocalSend, Brave Origin…).
[omarchy]
Server = https://pkgs.omarchy.org/stable/\$arch

# karchy (D-51): karchy's own packages, built from Nulifyer/karchy.
[karchy]
SigLevel = Required
Server = https://example.invalid/repo-nightly"
new="$options

[core]
Server = https://mirror.example/\$repo/os/\$arch

[extra]
Server = https://mirror.example/\$repo/os/\$arch

# An example of a custom package repository.
#[custom]
#Server = file:///home/custompkgs

# karchy (D-51): karchy's own packages, built from Nulifyer/karchy.
[karchy]
SigLevel = Required
Server = https://example.invalid/repo-nightly

# karchy (D-03): Omarchy's repository, listed after Arch's; used for the
# Omarchy apps karchy picks (Omasnap, omacalc, LocalSend, Brave Origin…).
[omarchy]
Server = https://pkgs.omarchy.org/stable/\$arch"

printf '%s\n' "$old" >"$conf"
chmod 640 "$conf"
migrate
is "karchy's file: [karchy] and its comment move above [omarchy] and its comment" "$(cat "$conf")" "$new"
is "…pacman reads it in the new order" "$(repos)" "core extra karchy omarchy "
is "…it keeps its mode, says nothing and leaves no temporary file" "$(stat -c %a "$conf") $(said) $(leftovers)" "640  0"
cp "$conf" "$work/once"
migrate
is "…run again, nothing changes" "$(same "$conf" "$work/once" && echo same) $(said)" "same "

printf '%s\n' "$new" >"$conf"
cp "$conf" "$work/before"
migrate
is "a file already in the new order is left as it is" "$(same "$conf" "$work/before" && echo same) $(said)" "same "

printf '%s\n' "$options" '' '[core]' 'Server = https://mirror.example/core' '' '[karchy]' 'Server = https://example.invalid/r' >"$conf"
cp "$conf" "$work/before"
migrate
is "a file with no [omarchy] is left as it is" "$(same "$conf" "$work/before" && echo same) $(said)" "same "

printf '%s\n' "$options" '' '[core]' 'Server = https://mirror.example/core' '' '[omarchy]' 'Server = https://example.invalid/o' >"$conf"
cp "$conf" "$work/before"
migrate
is "a file with no [karchy] is left as it is" "$(same "$conf" "$work/before" && echo same) $(said)" "same "

# Edited by hand: a repository of the person's own between the two and one
# after [karchy], spaces around its header, a commented-out line in
# its section, and the next section's comment directly after it.
printf '%s\n' "$options" '' '[omarchy]' 'Server = https://example.invalid/o' '' '[mine]' 'Server = file:///srv/mine' '' \
  '# karchy' ' [karchy] ' 'SigLevel = Required' '#Server = https://example.invalid/old' 'Server = https://example.invalid/k' '' \
  '# also mine' '[later]' 'Server = file:///srv/later' >"$conf"
migrate
is "a file edited by hand: only [karchy]'s lines move" "$(cat "$conf")" "$(printf '%s\n' "$options" '' '# karchy' ' [karchy] ' \
  'SigLevel = Required' '#Server = https://example.invalid/old' 'Server = https://example.invalid/k' '' '[omarchy]' \
  'Server = https://example.invalid/o' '' '[mine]' 'Server = file:///srv/mine' '' '# also mine' '[later]' 'Server = file:///srv/later')"
is "…in pacman's order" "$(repos)" "karchy omarchy mine later "

printf '%s\n' "$old" | sed 's/$/\r/' >"$conf"
printf '%s\n' "$new" | sed 's/$/\r/' >"$work/want"
migrate
is "a file with Windows line endings keeps them" "$(same "$conf" "$work/want" && echo same) $(said)" "same "
is "…in pacman's order" "$(repos)" "core extra karchy omarchy "

printf '%s' "$old" >"$conf"
migrate
is "a file without a last line ending gets one" "$(cat "$conf"; echo "|$(tail -c1 "$conf" | od -An -c | tr -d ' ')")" "$new
|\\n"

printf '%s\n' "$old" '' '[karchy]' 'Server = https://example.invalid/again' >"$conf"
cp "$conf" "$work/before"
migrate
is "[karchy] twice: the file is left as it is, and it says why" "$(same "$conf" "$work/before" && echo same) $(said)" \
  "same $conf wasn't changed (it has [karchy] or [omarchy] more than once): [karchy] stays after [omarchy]."

printf '%s\n' '[options]' 'Include = /nonexistent/karchy-test/*' 'Architecture = auto' '' '[omarchy]' 'Server = https://example.invalid/o' '' '[karchy]' 'Server = https://example.invalid/k' >"$conf"
cp "$conf" "$work/before"
if pacman-conf --config "$conf" --repo-list >/dev/null 2>&1; then
  echo "skip a file pacman-conf can't read: this pacman-conf reads a missing Include"
else
  migrate
  is "a file pacman-conf can't read is left as it is" "$(same "$conf" "$work/before" && echo same) $(said)" \
    "same $conf wasn't changed (pacman-conf can't read it): [karchy] stays after [omarchy]."
fi

printf '%s\n' "$old" >"$work/real.conf"
ln -sfn "$work/real.conf" "$conf"
migrate
is "a link is left as it is" "$(readlink "$conf") $(same "$work/real.conf" <(printf '%s\n' "$old") && echo same) $(said)" \
  "$work/real.conf same $conf wasn't changed (it isn't a plain file): [karchy] stays after [omarchy]."
rm "$conf"

migrate
is "no pacman.conf: nothing to do" "$? $(said)" "0 "

(( fails )) || echo "repo-order-migration: all as expected"
exit "$fails"
