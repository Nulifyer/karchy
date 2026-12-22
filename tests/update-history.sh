#!/bin/bash
# karchy-update-history against a made-up pacman.log: which transactions are
# updates, how a run of `karchy update` becomes one, the karchy release
# before and after, and the snapshot from before each: the restore point
# karchy update records (D-223), else snap-pac's first pre, and why one is
# gone.
# Usage: tests/update-history.sh [repo root]
set -uo pipefail
root=$(realpath "${1:-.}")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
pass=0 failures=0
check() { if [[ $2 == "$3" ]]; then pass=$((pass + 1)); else failures=$((failures + 1)); echo "FAIL: $1: got [$2] want [$3]"; fi; }

cat >"$tmp/pacman.log" <<'LOG'
[2026-11-20T10:00:00+0100] [PACMAN] Running 'pacman -S --noconfirm karchy'
[2026-11-20T10:00:01+0100] [ALPM] running '05-snap-pac-pre.hook'...
[2026-11-20T10:00:01+0100] [ALPM-SCRIPTLET] ==> root: 10
[2026-11-20T10:00:02+0100] [ALPM] transaction started
[2026-11-20T10:00:03+0100] [ALPM] installed karchy (0.1.0rc18-1)
[2026-11-20T10:00:04+0100] [ALPM] transaction completed
[2026-11-20T10:00:05+0100] [ALPM] running 'zz-snap-pac-post.hook'...
[2026-11-20T10:00:05+0100] [ALPM-SCRIPTLET] ==> root: 11
[2026-11-21T09:00:00+0100] [PACMAN] Running 'pacman -S mpv'
[2026-11-21T09:00:01+0100] [ALPM] running '05-snap-pac-pre.hook'...
[2026-11-21T09:00:01+0100] [ALPM-SCRIPTLET] ==> root: 12
[2026-11-21T09:00:02+0100] [ALPM] transaction started
[2026-11-21T09:00:03+0100] [ALPM] installed mpv (1:0.40.0-3)
[2026-11-21T09:00:04+0100] [ALPM] transaction completed
[2026-11-22T20:00:00+0100] [PACMAN] Running 'pacman --color auto -Sy --needed --noconfirm archlinux-keyring'
[2026-11-22T20:00:01+0100] [ALPM] running '05-snap-pac-pre.hook'...
[2026-11-22T20:00:01+0100] [ALPM-SCRIPTLET] ==> root: 14
[2026-11-22T20:00:02+0100] [ALPM] transaction started
[2026-11-22T20:00:03+0100] [ALPM] upgraded archlinux-keyring (20261101-1 -> 20261120-1)
[2026-11-22T20:00:03+0100] [ALPM-SCRIPTLET] ==> Appending keys from archlinux.gpg...
[2026-11-22T20:00:04+0100] [ALPM] transaction completed
[2026-11-22T20:00:05+0100] [ALPM] running 'zz-snap-pac-post.hook'...
[2026-11-22T20:00:05+0100] [ALPM-SCRIPTLET] ==> root: 15
[2026-11-22T20:01:00+0100] [PACMAN] Running 'pacman --color auto -Syu --noconfirm'
[2026-11-22T20:01:01+0100] [ALPM] running '05-snap-pac-pre.hook'...
[2026-11-22T20:01:01+0100] [ALPM-SCRIPTLET] ==> root: 16
[2026-11-22T20:01:02+0100] [ALPM] transaction started
[2026-11-22T20:01:03+0100] [ALPM] upgraded karchy (0.1.0rc18-1 -> 0.1.0rc19-1)
[2026-11-22T20:01:03+0100] [ALPM] upgraded linux (7.3.5.arch1-1 -> 7.3.6.arch1-1)
[2026-11-22T20:01:03+0100] [ALPM] installed newdep (1.0-1)
[2026-11-22T20:01:09+0100] [ALPM] transaction completed
[2026-11-22T20:01:30+0100] [PACMAN] Running 'pacman --color auto -Rn --noconfirm -- thunar-volman'
[2026-11-22T20:01:31+0100] [ALPM] transaction started
[2026-11-22T20:01:32+0100] [ALPM] removed thunar-volman (4.20.0-2)
[2026-11-22T20:01:33+0100] [ALPM] transaction completed
[2026-11-23T08:00:00+0100] [PACMAN] Running 'pacman -U /tmp/karchy.pkg.tar.zst'
[2026-11-23T08:00:02+0100] [ALPM] transaction started
[2026-11-23T08:00:03+0100] [ALPM] downgraded karchy (0.1.0rc19-1 -> 0.1.0rc18-1)
[2026-11-23T08:00:04+0100] [ALPM] transaction completed
[2026-11-23T09:00:00+0100] [PACMAN] Running 'pacman -Syu'
[2026-11-23T09:00:01+0100] [ALPM] running '05-snap-pac-pre.hook'...
[2026-11-23T09:00:01+0100] [ALPM-SCRIPTLET] ==> root: 20
[2026-11-23T09:00:02+0100] [ALPM] transaction started
[2026-11-23T09:00:03+0100] [ALPM] upgraded curl (8.19.0-1 -> 8.19.1-1)
LOG
# The run of 22 Nov, 20:00 to 20:02 (+0100), as karchy update records it.
start=$(date -d '2026-11-22T20:00:00+0100' +%s)
echo "$start $((start + 120))" >"$tmp/runs"
echo "not a run" >>"$tmp/runs"
echo '[{"number":16,"type":"pre"},{"number":17,"type":"post"}]' >"$tmp/snapshots"

# What is installed now: as the log's last completed change left it.
printf '%s\n' "karchy 0.1.0rc18-1" "linux 7.3.6.arch1-1" "archlinux-keyring 20261120-1" "newdep 1.0-1" "curl 8.19.0-1" >"$tmp/installed"
export KARCHY_UPDATE_INSTALLED=$tmp/installed
export KARCHY_UPDATE_FREE=0.5

history() {
  KARCHY_PACMAN_LOG=$tmp/pacman.log KARCHY_UPDATE_RUNS=$tmp/runs KARCHY_UPDATE_SNAPSHOTS=$tmp/snapshots \
    "$root/bin/karchy-update-history" "$@"
}
out=$(history)

# Updates are the transactions that upgraded or downgraded something: the
# first install of karchy and the app are none, and neither is the one
# pacman never completed. Newest first.
check "two updates" "$(jq '.updates | length' <<<"$out")" 2
check "newest first" "$(jq -c '[.updates[].packages[0].action]' <<<"$out")" '["downgraded","upgraded"]'

# The run's three transactions are one update: the keys, the packages, and
# what karchy retired.
run=$(jq -c '.updates[1]' <<<"$out")
check "the run's packages" "$(jq -c '[.packages[] | .name + ":" + .action]' <<<"$run")" \
  '["archlinux-keyring:upgraded","karchy:upgraded","linux:upgraded","newdep:installed","thunar-volman:removed"]'
check "the run's count" "$(jq .count <<<"$run")" 5
check "the run's times" "$(jq -c '[.time, .finished]' <<<"$run")" "[$((start + 2)),$((start + 93))]"
check "the release before and after" "$(jq -c .karchy <<<"$run")" '{"before":"0.1.0rc18","after":"0.1.0rc19"}'
check "versions" "$(jq -c '.packages[1] | [.old, .new]' <<<"$run")" '["0.1.0rc18-1","0.1.0rc19-1"]'
check "an install has no old version" "$(jq -c '.packages[3] | [.old, .new]' <<<"$run")" '["","1.0-1"]'
check "a removal has no new version" "$(jq -c '.packages[4] | [.old, .new]' <<<"$run")" '["4.20.0-2",""]'
# The snapshot from before the run's first change; it is gone by now.
check "the run's snapshot" "$(jq -c .snapshot <<<"$run")" \
  '{"number":14,"kind":"pre","exists":false,"date":null,"description":null,"gone":"earlier"}'

# A downgrade by hand, with no snapshot taken.
check "a downgrade" "$(jq -c '.updates[0] | [.karchy.before, .karchy.after, .snapshot]' <<<"$out")" '["0.1.0rc19","0.1.0rc18",null]'

# Without the record of the run, each transaction stands by itself, and the
# removal alone is no update.
out=$(KARCHY_UPDATE_RUNS=$tmp/none KARCHY_PACMAN_LOG=$tmp/pacman.log KARCHY_UPDATE_SNAPSHOTS=$tmp/snapshots "$root/bin/karchy-update-history")
check "unrecorded: three updates" "$(jq -c '[.updates[].count]' <<<"$out")" '[1,3,1]'
check "unrecorded: a snapshot that is there" "$(jq -c '.updates[1].snapshot | [.number, .exists, .gone]' <<<"$out")" '[16,true,null]'

# Who may not ask root for the snapshots is not told they are gone.
out=$(KARCHY_UPDATE_SNAPSHOTS=none KARCHY_UPDATE_RUNS=$tmp/runs KARCHY_PACMAN_LOG=$tmp/pacman.log "$root/bin/karchy-update-history")
check "snapshots unknown" "$(jq -c '.updates[1].snapshot | [.number, .exists, .gone]' <<<"$out")" '[14,null,null]'

# Nothing is undone while the packages are as the log left them.
check "in effect" "$(history | jq -c '[.updates[].undone]')" '[false,false]'
# The system went back to before the downgrade (a snapshot restored): karchy
# is rc19 again, so the newest update is undone and the one before it is not.
sed -i 's/^karchy .*/karchy 0.1.0rc19-1/' "$tmp/installed"
check "the newest undone" "$(history | jq -c '[.updates[].undone]')" '[true,false]'
# The chain stops at the first update still in effect, whatever the versions
# of the ones before it.
printf '%s\n' "karchy 0.1.0rc19-1" "linux 7.3.5.arch1-1" "archlinux-keyring 20261101-1" >"$tmp/installed"
check "stops at one in effect" "$(history | jq -c '[.updates[].undone]')" '[true,false]'
printf '%s\n' "karchy 0.1.0rc18-1" "linux 7.3.5.arch1-1" "archlinux-keyring 20261101-1" >"$tmp/installed"
check "undone only behind an undone one" "$(history | jq -c '[.updates[].undone]')" '[false,false]'
printf '%s\n' "karchy 0.1.0rc18-1" "linux 7.3.6.arch1-1" "archlinux-keyring 20261120-1" "newdep 1.0-1" >"$tmp/installed"

# After the restore, a later update: the log upgrades karchy from rc19, the
# version before the downgrade, which only going back explains. The
# downgrade stays undone under the new update; the run before it does not.
cp "$tmp/pacman.log" "$tmp/pacman.log.kept"
cat >>"$tmp/pacman.log" <<'LOG'
[2026-11-24T09:00:00+0100] [PACMAN] Running 'pacman -Syu'
[2026-11-24T09:00:02+0100] [ALPM] transaction started
[2026-11-24T09:00:03+0100] [ALPM] upgraded karchy (0.1.0rc19-1 -> 0.1.0rc20-1)
[2026-11-24T09:00:04+0100] [ALPM] transaction completed
LOG
printf '%s\n' "karchy 0.1.0rc20-1" "linux 7.3.6.arch1-1" "archlinux-keyring 20261120-1" "newdep 1.0-1" >"$tmp/installed"
check "undone under a later update" "$(history | jq -c '[.updates[] | [.karchy.after, .undone]]')" \
  '[["0.1.0rc20",false],["0.1.0rc18",true],["0.1.0rc19",false]]'
# The new update's release before is the one it was upgraded from.
check "the release after a restore" "$(history | jq -c '.updates[0].karchy')" '{"before":"0.1.0rc19","after":"0.1.0rc20"}'
# A restore to before the run, then two updates. The first shows the restore
# by linux, the second by the keyring: neither of them is undone, and both
# the run and the downgrade are.
cp "$tmp/pacman.log.kept" "$tmp/pacman.log"
cat >>"$tmp/pacman.log" <<'LOG'
[2026-11-24T09:00:02+0100] [ALPM] transaction started
[2026-11-24T09:00:03+0100] [ALPM] upgraded linux (7.3.5.arch1-1 -> 7.3.7.arch1-1)
[2026-11-24T09:00:04+0100] [ALPM] transaction completed
[2026-11-24T10:00:02+0100] [ALPM] transaction started
[2026-11-24T10:00:03+0100] [ALPM] upgraded archlinux-keyring (20261101-1 -> 20261125-1)
[2026-11-24T10:00:04+0100] [ALPM] transaction completed
LOG
printf '%s\n' "karchy 0.1.0rc18-1" "linux 7.3.7.arch1-1" "archlinux-keyring 20261125-1" >"$tmp/installed"
check "what came after a restore is not undone" "$(history | jq -c '[.updates[] | [.packages[0].name, .undone]]')" \
  '[["archlinux-keyring",false],["linux",false],["karchy",true],["archlinux-keyring",true]]'
mv "$tmp/pacman.log.kept" "$tmp/pacman.log"
printf '%s\n' "karchy 0.1.0rc18-1" "linux 7.3.6.arch1-1" "archlinux-keyring 20261120-1" "newdep 1.0-1" >"$tmp/installed"

check "the limit" "$(history --limit 1 | jq -c '[.updates[].time]')" "[$(date -d '2026-11-23T08:00:02+0100' +%s)]"
check "no log" "$(KARCHY_PACMAN_LOG=$tmp/none KARCHY_UPDATE_SNAPSHOTS=none "$root/bin/karchy-update-history")" '{"updates":[]}'
code=0
history --all >/dev/null 2>&1 || code=$?
check "a wrong argument" "$code" 2

# A run that took its restore point (D-223): the record's third number is
# the update's snapshot, whatever snap-pac logged (here nothing: the run's
# pacman skipped it).
cp "$tmp/pacman.log" "$tmp/pacman.log.kept"
cat >>"$tmp/pacman.log" <<'LOG'
[2026-11-25T09:00:00+0100] [PACMAN] Running 'pacman --color auto -Syu --noconfirm'
[2026-11-25T09:00:02+0100] [ALPM] transaction started
[2026-11-25T09:00:03+0100] [ALPM] upgraded curl (8.19.0-1 -> 8.19.1-1)
[2026-11-25T09:00:04+0100] [ALPM] transaction completed
LOG
point_start=$(date -d '2026-11-25T08:59:00+0100' +%s)
cp "$tmp/runs" "$tmp/runs.kept"
echo "$point_start $((point_start + 120)) 30" >>"$tmp/runs"
printf '%s\n' "karchy 0.1.0rc18-1" "linux 7.3.6.arch1-1" "archlinux-keyring 20261120-1" "newdep 1.0-1" "curl 8.19.1-1" >"$tmp/installed"
# What storage-snapshots lists: the restore point, with its date and name.
snaps() {
  jq -c -n --argjson extra "${1:-[]}" '[{number: 16, type: "pre", important: false, cleanup: "number"},
    {number: 30, type: "single", date: 1795680000, description: "Before update: 1 package", important: true, cleanup: "number"}] + $extra' >"$tmp/snapshots"
}
snaps
check "a restore point" "$(history | jq -c '.updates[0].snapshot')" \
  '{"number":30,"kind":"restore point","exists":true,"date":1795680000,"description":"Before update: 1 package","gone":null}'
# Gone, with 10 newer important ones: the limit. With 5 and a disk under
# 20% free: space. With fewer, or with room: deleted.
newer() { jq -c -n --argjson n "$1" --argjson important "$2" '[range(0; $n) | {number: (31 + .), type: "single", important: $important, cleanup: "number"}]'; }
gone() { snaps "$1"; jq -c 'del(.[] | select(.number == 30))' "$tmp/snapshots" >"$tmp/s" && mv "$tmp/s" "$tmp/snapshots"; KARCHY_UPDATE_FREE=$2 history | jq -r '.updates[0].snapshot | "\(.exists) \(.gone)"'; }
check "gone: the limit" "$(gone "$(newer 10 true)" 0.5)" "false limit"
check "gone: space" "$(gone "$(newer 5 true)" 0.1)" "false space"
check "gone: not for space with room" "$(gone "$(newer 5 true)" 0.5)" "false deleted"
check "gone: plain ones don't count" "$(gone "$(newer 12 false)" 0.5)" "false deleted"
check "gone: too few for space" "$(gone "$(newer 4 true)" 0.1)" "false deleted"
# A pre counts every newer snapshot: 10 for the limit, 4 under 20% free.
check "pre gone: the limit" "$(KARCHY_UPDATE_RUNS=$tmp/none KARCHY_UPDATE_SNAPSHOTS=$tmp/snapshots KARCHY_PACMAN_LOG=$tmp/pacman.log.kept \
  bash -c 'jq -c -n "[range(0; 10) | {number: (20 + .), type: \"pre\", important: false, cleanup: \"number\"}]" >"$KARCHY_UPDATE_SNAPSHOTS"; "$0" | jq -r ".updates[1].snapshot.gone"' "$root/bin/karchy-update-history")" "limit"
mv "$tmp/pacman.log.kept" "$tmp/pacman.log"
mv "$tmp/runs.kept" "$tmp/runs"

# karchy update's own reading of the log, which decides whether the run's
# restore point is kept and the run recorded. An update of thousands of
# lines counts as started, as a short one does (under the script's pipefail).
started() {
  (
    set -euo pipefail
    # shellcheck disable=SC2034  # read by the function under test
    log_start=$1
    eval "$(sed -n '/^transaction_started() {/,/^}/p' "$root/bin/karchy-update" | sed "s|/var/log/pacman.log|$tmp/long.log|")"
    if transaction_started; then echo yes; else echo no; fi
  )
}
{
  echo "[2026-11-26T09:00:00+0100] [PACMAN] Running 'pacman --color auto -Syu --noconfirm'"
  echo "[2026-11-26T09:00:02+0100] [ALPM] transaction started"
  for ((i = 0; i < 5000; i++)); do echo "[2026-11-26T09:00:03+0100] [ALPM] upgraded some-package-$i (1.2.3-1 -> 1.2.4-1)"; done
} >"$tmp/long.log"
check "a long update started" "$(started 0)" yes
check "nothing started after the log's end" "$(started 5002)" no
check "nothing started before the transaction's line" "$(started 2)" no

echo "update history: $pass passed, $failures failed"
((failures == 0))
