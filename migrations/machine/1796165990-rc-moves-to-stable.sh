# karchy's rc channel is retired (D-228): karchy has two channels, nightly
# and stable, which takes what nightly held a week before. A computer on rc
# moves to stable here. This karchy reaches rc machines with the first stable
# release, which rc's repository takes as its last, so stable has a release
# by then; the update after this one installs from stable.
#
# It rewrites /etc/pacman.d/karchy-server as `karchy channel set stable`
# does, and drops pacman's copy of rc's database (pacman keeps a copy newer
# than the server's, and stable's can be older), so the next sync takes
# stable's. Nothing is installed here: stable's versions are the same or
# newer than rc's last ones, so the next update's upgrade brings them.
#
# When stable has no release to move to (a computer on rc with a karchy
# installed by hand from a build), it changes nothing and fails, so it runs
# again with the next update. A computer on nightly or stable is left alone.
# KARCHY_MIGRATE_TEST_ROOT (tests/rc-moves-to-stable.sh) puts the files
# under a folder of the test's own.
root=${KARCHY_MIGRATE_TEST_ROOT:-}
server_file=$root/etc/pacman.d/karchy-server
[[ -f $server_file ]] || exit 0
channel=$(sed -n 's/^# channel=//p' "$server_file" | head -n 1)
[[ $channel == rc ]] || exit 0

base=$(sed -n 's|^Server *= *\(.*\)/repo-rc$|\1|p' "$server_file" | head -n 1)
[[ -n $base ]] || { echo "can't read the repository address from $server_file; left on rc"; exit 1; }
if ! curl -fsL --max-time 30 -o /dev/null "$base/repo-stable/karchy.db"; then
  echo "the stable channel has no release at $base/repo-stable; left on rc, and this runs again with the next update"
  exit 1
fi

tmp=$(mktemp "$server_file.XXXXXX")
printf '# karchy release channel (D-61). Change it with: karchy channel set <stable|nightly>\n# channel=stable\nServer = %s/repo-stable\n' \
  "$base" >"$tmp"
chmod 644 "$tmp"
mv "$tmp" "$server_file"
rm -f "$root"/var/lib/pacman/sync/karchy.{db,db.sig,files,files.sig}
echo "moved from rc to stable ($base/repo-stable)"
echo "karchy's rc channel is retired: this computer now gets karchy's updates from the stable channel." 2>/dev/null >&3 || true
