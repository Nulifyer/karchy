#!/bin/bash
# karchy-migrate (D-198): a computer's migrations (machine/) and each
# person's (user/). baseline marks every shipped one done without running
# it; run runs the rest in name order, the computer's first, keeps going past
# a failure, and leaves a failed one pending with its log. The first run of
# the computer's part takes its marks from the homes. Folders with no
# migrations, and marks of migrations no longer shipped, change nothing. Then
# the shipped migrations: each in the right folder, and the package's
# /etc/skel marks.
# Usage: tests/migrations.sh [repo root]
# shellcheck disable=SC2016,SC2012,SC2126,SC2034  # migration bodies are written literally; test file names are plain; pkgdir is the PKGBUILD's
set -uo pipefail
root=$(realpath "${1:-.}")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
pass=0 failures=0
check() { if [[ $2 == "$3" ]]; then pass=$((pass + 1)); else failures=$((failures + 1)); echo "FAIL: $1: got [$2] want [$3]"; fi; }

export KARCHY_PATH=$tmp/karchy XDG_STATE_HOME=$tmp/state HOME=$tmp/home
# The computer's folders, under a root of the test's own.
export KARCHY_MIGRATE_TEST_ROOT=$tmp/machine
mkdir -p "$KARCHY_PATH/migrations/user" "$HOME"
m=$KARCHY_PATH/migrations/user
done_dir=$XDG_STATE_HOME/karchy/migrations
mm=$KARCHY_MIGRATE_TEST_ROOT/usr/share/karchy/migrations/machine
machine_marks=$KARCHY_MIGRATE_TEST_ROOT/var/lib/karchy/migrations
migrate() { "$root/bin/karchy-migrate" "$@"; }

# ---- a person's migrations
# No migrations folder at all: nothing to do, success.
rmdir "$m"
out=$(migrate run --user); check "run without migrations" "$?:$out" "0:"
mkdir -p "$m"

# A fresh user: baseline marks the shipped ones, which then never run.
echo 'echo ran >>"$HOME/old"' >"$m/1700000000-old.sh"
migrate baseline
check "baseline marks" "$(ls "$done_dir")" "1700000000-old.sh"
out=$(migrate run --user); check "baseline then run" "$?:$out" "0:"
check "baselined migration did not run" "$(cat "$HOME/old" 2>/dev/null)" ""

# Later migrations: run in name order; a failing one doesn't stop the rest.
echo 'echo a >>"$HOME/order"' >"$m/1800000000-a.sh"
printf 'echo before-failure\nfalse\necho after\n' >"$m/1800000100-broken.sh"
echo 'set -e; false; echo never' >"$m/1800000150-strict.sh"
echo 'echo c >>"$HOME/order"' >"$m/1800000200-c.sh"
out=$(migrate run --user); rc=$?
check "run exit code with a failure" "$rc" "1"
# Migrations run with errexit: a failing command fails one even when its
# last command succeeds.
check "run report" "$out" $'done 1800000000-a.sh\nfailed 1800000100-broken.sh\nfailed 1800000150-strict.sh\ndone 1800000200-c.sh'
check "broken stopped at the failure" "$(cat "$done_dir/1800000100-broken.sh.log")" "before-failure"
check "order" "$(tr '\n' ' ' <"$HOME/order")" "a c "
check "failed not marked" "$([[ -e $done_dir/1800000150-strict.sh ]] && echo marked || echo pending)" "pending"
check "failed log kept" "$([[ -f $done_dir/1800000150-strict.sh.log ]] && echo yes)" "yes"
check "done log removed" "$([[ -e $done_dir/1800000000-a.sh.log ]] && echo kept || echo gone)" "gone"

# The next run tries only the failed one again; once fixed it is marked.
echo 'echo fixed >>"$HOME/fixed"' >"$m/1800000150-strict.sh"
out=$(migrate run --user); check "retry" "$?:$out" $'1:failed 1800000100-broken.sh\ndone 1800000150-strict.sh'
check "status" "$(migrate status --user | grep -c '^done ')" "4"
echo 'echo fixed' >"$m/1800000100-broken.sh"
out=$(migrate run --user); check "retry fixed" "$?:$out" "0:done 1800000100-broken.sh"
check "ran once each" "$(tr '\n' ' ' <"$HOME/order")" "a c "
check "status" "$(migrate status --user | grep -c '^done ')" "5"
# A migration doesn't read the terminal.
echo 'read -r line || echo no-input >>"$HOME/stdin"' >"$m/1800000300-stdin.sh"
out=$(echo typed | migrate run --user); check "stdin is empty" "$out:$(cat "$HOME/stdin")" "done 1800000300-stdin.sh:no-input"

# ---- the computer's migrations
# A computer from before D-198: its marks were in the homes of whoever
# updated. Done where a home has the mark and no home has a failure log;
# the rest run.
mkdir -p "$mm"
for name in 1700000000-everyone 1700000100-one-home 1700000200-failed-elsewhere 1700000300-nowhere; do
  echo "echo $name >>\"$tmp/machine-ran\"" >"$mm/$name.sh"
done
mkdir -p "$KARCHY_MIGRATE_TEST_ROOT/home/tester/.local/state/karchy/migrations" "$KARCHY_MIGRATE_TEST_ROOT/home/adult/.local/state/karchy/migrations"
t=$KARCHY_MIGRATE_TEST_ROOT/home/tester/.local/state/karchy/migrations a=$KARCHY_MIGRATE_TEST_ROOT/home/adult/.local/state/karchy/migrations
touch "$t/1700000000-everyone.sh" "$a/1700000000-everyone.sh" "$t/1700000100-one-home.sh" \
  "$t/1700000200-failed-elsewhere.sh" "$a/1700000200-failed-elsewhere.sh.log"
check "pending before the first run" "$(migrate status --machine | grep -c '^pending ')" "4"
out=$(migrate run --machine); rc=$?
check "first run: from the homes" "$rc:$out" $'0:done machine/1700000200-failed-elsewhere.sh\ndone machine/1700000300-nowhere.sh'
check "first run: ran" "$(tr '\n' ' ' <"$tmp/machine-ran")" "1700000200-failed-elsewhere 1700000300-nowhere "
check "computer's marks" "$(ls "$machine_marks" | tr '\n' ' ')" "1700000000-everyone.sh 1700000100-one-home.sh 1700000200-failed-elsewhere.sh 1700000300-nowhere.sh "
# Later runs look only at the computer's marks: a home's doesn't count.
echo "echo later >>\"$tmp/machine-ran\"" >"$mm/1800000000-later.sh"
touch "$t/1800000000-later.sh"
out=$(migrate run --machine); check "later run" "$?:$out" "0:done machine/1800000000-later.sh"
out=$(migrate run --machine); check "nothing left" "$?:$out" "0:"
# run: the computer's first, then the person's.
echo 'echo m >>"$HOME/both"' >"$mm/1900000000-both.sh"
echo 'echo u >>"$HOME/both"' >"$m/1900000000-both.sh"
out=$(migrate run); check "run: both" "$?:$out" $'0:done machine/1900000000-both.sh\ndone 1900000000-both.sh'
check "run: the computer's first" "$(tr '\n' ' ' <"$HOME/both")" "m u "
check "status lists both" "$(migrate status | grep -c 1900000000-both.sh)" "2"
# A failed computer migration: pending, its log in the computer's marks.
echo 'echo nope; false' >"$mm/1900000100-fails.sh"
out=$(migrate run); check "run: computer's failure" "$?:$out" "1:failed machine/1900000100-fails.sh"
check "computer's log" "$(cat "$machine_marks/1900000100-fails.sh.log")" "nope"
check "computer's log is root's alone" "$(stat -c %a "$machine_marks/1900000100-fails.sh.log")" "600"
check "computer's marks are readable" "$(stat -c %a "$machine_marks/1900000000-both.sh")" "644"
# A new computer: baseline --machine marks every shipped one.
rm -rf "$machine_marks"
migrate baseline --machine
check "baseline --machine" "$(migrate status --machine | grep -c '^pending ')" "0"
# Root runs only the packaged migrations, and a person can't run them.
unset KARCHY_MIGRATE_TEST_ROOT
out=$(migrate run --machine 2>&1); check "run --machine needs root" "$?" "2"
grep -q '^machine_migrations=$test_root/usr/share/karchy/migrations/machine$' "$root/bin/karchy-migrate"
check "computer's migrations come from /usr/share/karchy" "$?" "0"
grep -q 'sudo -n /usr/bin/karchy-migrate run --machine' "$root/bin/karchy-migrate"
check "the computer's part through the packaged command" "$?" "0"

# ---- a line written to fd 3 is shown as it runs, on karchy-migrate's
# stderr, indented as karchy update's notes, while stdout keeps only done
# and failed lines; it is also in no way fatal where fd 3 isn't open.
rm -rf "$m" "$done_dir"
mkdir -p "$m"
printf 'echo to-the-log\necho "Building the boot images" 2>/dev/null >&3 || true\nfalse\n' >"$m/1900000000-slow.sh"
out=$(migrate run --user 2>"$tmp/err")
check "fd 3: stdout has only the result" "$out" "failed 1900000000-slow.sh"
check "fd 3: the line is shown on stderr, indented" "$(cat "$tmp/err")" "      Building the boot images"
check "fd 3: the log has the rest" "$(cat "$done_dir/1900000000-slow.sh.log")" "to-the-log"
check "fd 3: without it the line is harmless" "$(bash -euo pipefail <(head -n 2 "$m/1900000000-slow.sh") 2>&1; echo $?)" $'to-the-log\n0'

# ---- folders with no migrations, as between one migration and the next
# (every one shipped was removed once every computer had run it, D-235):
# every command succeeds, a README isn't run or marked, and the marks of
# migrations no longer shipped are ignored.
export KARCHY_MIGRATE_TEST_ROOT=$tmp/machine
rm -rf "$m" "$done_dir" "$mm" "$machine_marks"
mkdir -p "$m" "$mm"
echo '# the naming rule' >"$m/README.md"
echo '# the naming rule' >"$mm/README.md"
out=$(migrate run); check "empty: run" "$?:$out" "0:"
out=$(migrate status); check "empty: status" "$?:$out" "0:"
migrate baseline && migrate baseline --machine
check "empty: baseline" "$?:$(find "$done_dir" "$machine_marks" -type f ! -name .lock | wc -l)" "0:0"
touch "$done_dir/1700000000-gone.sh" "$machine_marks/1700000000-gone.sh" "$machine_marks/1700000100-failed-gone.sh.log"
out=$(migrate status); check "stale marks: status" "$?:$out" "0:"
out=$(migrate run); check "stale marks: run" "$?:$out" "0:"
echo 'echo new >>"$HOME/new"' >"$m/1900000500-new.sh"
echo 'echo new-machine >>"$HOME/new"' >"$mm/1900000500-new.sh"
out=$(migrate status); check "a new one after them: pending" "$out" $'pending machine/1900000500-new.sh\npending 1900000500-new.sh'
out=$(migrate run); check "a new one after them: runs" "$?:$out" $'0:done machine/1900000500-new.sh\ndone 1900000500-new.sh'
unset KARCHY_MIGRATE_TEST_ROOT

# ---- the shipped migrations
shipped=$root/migrations
check "nothing outside machine/ and user/" "$(find "$shipped" -maxdepth 1 -type f | wc -l)" "0"
# The folders stay in the repository, so a new migration has its place.
check "the folders are there" "$([[ -d $shipped/machine && -d $shipped/user ]] && echo yes)" "yes"
# A person's part runs for standard users too, at login: never sudo or root.
check "user/ calls no sudo" "$(find "$shipped/user" -name '*.sh' -exec grep -hE '^[^#]*(sudo|pkexec) ' {} + | wc -l)" "0"
# The computer's part runs as root once: nothing of a person's.
check "machine/ touches no home" "$(find "$shipped/machine" -name '*.sh' -exec grep -hE '^[^#]*(\$HOME|XDG_|systemctl --user|~/)' {} + | wc -l)" "0"
check "machine/ needs no sudo" "$(find "$shipped/machine" -name '*.sh' -exec grep -hE '^[^#]*sudo ' {} + | wc -l)" "0"
# Only migrations and the folder's README.
while IFS= read -r file; do
  [[ ${file##*/} =~ ^[0-9]{10}-[a-z0-9-]+\.sh$ || ${file##*/} == README.md ]] || check "name ${file#"$shipped"/}" "bad" "<unix time>-<what>.sh"
done < <(find "$shipped/machine" "$shipped/user" -type f)

# The package's /etc/skel marks: one per person's migration shipped.
pkg=$tmp/pkg
mkdir -p "$pkg"
(
  cd "$root" || exit 1
  pkgdir=$pkg
  eval "$(sed -n '/^  if \[\[ -d migrations \]\]; then$/,/^  fi$/p' packaging/pkgbuilds/karchy/PKGBUILD | grep -v 'cp -a migrations')"
)
check "skel marks" "$(ls "$pkg/etc/skel/.local/state/karchy/migrations" | tr '\n' ' ')" "$(find "$shipped/user" -name '*.sh' -printf '%f\n' | sort | tr '\n' ' ')"
# The baseline is in the one program that sets up any new account's home
# (D-139), which the installer runs for the first user; the installer marks
# the computer's too.
grep -q 'karchy-migrate baseline' "$root/system/users/user-setup" && grep -q 'user-setup' "$root/install/setup.sh"
check "installer baselines the first user" "$?" "0"
grep -q 'in_target karchy-migrate baseline --machine' "$root/install/setup.sh"
check "installer baselines the computer" "$?" "0"
# Every login runs a person's part.
unit=$root/default/systemd/user/karchy-migrate.service
check "login unit" "$(grep -c '^ExecStart=/usr/bin/karchy-migrate run --user$' "$unit")" "1"
check "login unit enabled" "$(readlink "$root/default/systemd/user/graphical-session.target.wants/karchy-migrate.service")" "../karchy-migrate.service"

echo "migrations: $pass passed, $failures failed"
((failures == 0))
