#!/bin/bash
# The migration that moves a computer from the retired rc channel to stable
# (D-228), run as karchy-migrate runs it, under a root of the test's own and
# with a stand-in curl: an rc computer moves when stable has a release, and
# loses pacman's copy of rc's database; without a stable release it changes
# nothing and fails, so it runs again; nightly and stable are left alone.
# Usage: tests/rc-moves-to-stable.sh [repo root]
set -uo pipefail
root=$(realpath "${1:-.}")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
pass=0 failures=0
check() { if [[ $2 == "$3" ]]; then pass=$((pass + 1)); else failures=$((failures + 1)); printf 'FAIL: %s:\n--- got\n%s\n--- want\n%s\n' "$1" "$2" "$3"; fi; }

migration=$(ls "$root"/migrations/machine/*-rc-moves-to-stable.sh)
base=https://github.com/o/karchy/releases/download
mkdir -p "$tmp/bin"
# The stand-in curl answers for repositories listed in $tmp/published.
cat >"$tmp/bin/curl" <<'C'
#!/bin/bash
url=${*: -1}
grep -qxF "$url" "$TMPDIR_TEST/published" 2>/dev/null
C
chmod +x "$tmp/bin/curl"
export PATH="$tmp/bin:$PATH" TMPDIR_TEST=$tmp

machine() { # machine CHANNEL: a computer's files on CHANNEL
  export KARCHY_MIGRATE_TEST_ROOT=$tmp/root-$1
  mkdir -p "$KARCHY_MIGRATE_TEST_ROOT/etc/pacman.d" "$KARCHY_MIGRATE_TEST_ROOT/var/lib/pacman/sync"
  printf '# karchy release channel (D-61). Change it with: karchy channel set <stable|rc|nightly>\n# channel=%s\nServer = %s/repo-%s\n' \
    "$1" "$base" "$1" >"$KARCHY_MIGRATE_TEST_ROOT/etc/pacman.d/karchy-server"
  touch "$KARCHY_MIGRATE_TEST_ROOT"/var/lib/pacman/sync/{karchy.db,karchy.db.sig,karchy.files,core.db}
}
run() { bash -euo pipefail "$migration" 3>"$tmp/fd3" 2>&1; }
server() { cat "$KARCHY_MIGRATE_TEST_ROOT/etc/pacman.d/karchy-server"; }
# shellcheck disable=SC2012  # plain test file names
sync_dbs() { (cd "$KARCHY_MIGRATE_TEST_ROOT/var/lib/pacman/sync" && ls | paste -sd' '); }

# rc, before stable has a release.
machine rc
before=$(server)
out=$(run); status=$?
check "no stable release: it fails, so it runs again" "$status" 1
check "and says why" "$out" "the stable channel has no release at $base/repo-stable; left on rc, and this runs again with the next update"
check "and changes nothing" "$(server)" "$before"
check "pacman's databases stay" "$(sync_dbs)" "core.db karchy.db karchy.db.sig karchy.files"

# rc, once stable has its first release.
echo "$base/repo-stable/karchy.db" >"$tmp/published"
out=$(run); status=$?
check "with a stable release it moves" "$status" 0
check "the server file names stable" "$(server)" "$(printf '# karchy release channel (D-61). Change it with: karchy channel set <stable|nightly>\n# channel=stable\nServer = %s/repo-stable' "$base")"
check "it is readable by everyone" "$(stat -c %a "$KARCHY_MIGRATE_TEST_ROOT/etc/pacman.d/karchy-server")" 644
check "rc's database copy is gone, the others stay" "$(sync_dbs)" "core.db"
check "the update shows one line" "$(cat "$tmp/fd3")" "karchy's rc channel is retired: this computer now gets karchy's updates from the stable channel."
after=$(server)
out=$(run); status=$?
check "run again, it does nothing" "$status:$(server)" "0:$after"

# nightly and stable stay.
for channel in nightly stable; do
  machine "$channel"
  before=$(server)
  out=$(run); status=$?
  check "$channel is left alone" "$status:$(server):$(sync_dbs)" "0:$before:core.db karchy.db karchy.db.sig karchy.files"
done

echo "rc-moves-to-stable: $pass passed, $failures failed"
((failures == 0))
