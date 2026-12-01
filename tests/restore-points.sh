#!/bin/bash
# Restore points (D-223) without root: what the root helper accepts and
# turns away, `karchy snapshot create`'s description and its answers to the
# password prompt, `karchy snapshot list`, and the machine migration against a
# made-up /etc (the old template's values replaced, a person's own kept, the
# boot menu's two lines added once, the menu rebuilt only when they were).
# Usage: tests/restore-points.sh [repo root]
# shellcheck disable=SC2016 # stub bodies are written literally
set -uo pipefail
root=$(realpath "${1:-.}")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
pass=0 failures=0
check() { if [[ $2 == "$3" ]]; then pass=$((pass + 1)); else failures=$((failures + 1)); echo "FAIL: $1: got [$2] want [$3]"; fi; }
helper=$root/system/snapper/restore-point
code() { "$@" >/dev/null 2>&1; echo $?; }

# ---- the root helper: the request is judged before who asks
check "check: a description" "$(code "$helper" check "Before editing /etc/fstab")" 0
check "check: empty" "$(code "$helper" check "  ")" 65
check "check: a line break" "$(code "$helper" check $'Before\nsomething')" 65
check "check: a tab" "$(code "$helper" check $'Before\tsomething')" 65
check "check: too long" "$(code "$helper" check "$(printf 'x%.0s' {1..121})")" 65
check "check: 120 bytes" "$(code "$helper" check "$(printf 'x%.0s' {1..120})")" 0
check "check: the reason" "$("$helper" check "" 2>&1)" "Type a description."
check "no verb" "$(code "$helper")" 64
check "another verb" "$(code "$helper" delete 5)" 64
check "two descriptions" "$(code "$helper" create one two)" 64
check "another option" "$(code "$helper" create --important "Before x")" 64
check "a bad description first" "$(code "$helper" create $'a\nb')" 65
if ((EUID != 0)); then
  check "create as a user" "$(code "$helper" create "Before x")" 77
  check "plain as a user" "$(code "$helper" create --plain "Before x")" 77
fi

# ---- karchy-snapshot-create, with a stand-in helper and pkexec
mkdir -p "$tmp/bin"
cat >"$tmp/stub-helper" <<'EOF'
#!/bin/bash
[[ $1 == check ]] && exec "$REAL_HELPER" "$@"
printf '%s\n' "$*" >>"$CALLS"
echo 48
EOF
cat >"$tmp/bin/pkexec" <<'EOF'
#!/bin/bash
echo "pkexec $1" >>"$CALLS"
[[ -n ${PKEXEC_EXIT:-} ]] && exit "$PKEXEC_EXIT"
exec "$@"
EOF
chmod +x "$tmp/stub-helper" "$tmp/bin/pkexec"
create() {
  : >"$tmp/calls"
  PATH=$tmp/bin:$PATH CALLS=$tmp/calls REAL_HELPER=$helper KARCHY_RESTORE_POINT=$tmp/stub-helper \
    "$root/bin/karchy-snapshot-create" "$@" 2>/dev/null
}
if ((EUID != 0)); then
  check "create prints the number" "$(create editing /etc/fstab)" 48
  check "through pkexec, Before in front" "$(cat "$tmp/calls")" "pkexec $tmp/stub-helper
create Before editing /etc/fstab"
  create "before the driver change" >/dev/null
  check "before is kept, capitalised" "$(tail -n 1 "$tmp/calls")" "create Before the driver change"
  create >/dev/null
  check "no description" "$(tail -n 1 "$tmp/calls")" "create Made by hand"
  check "json" "$(create --json "  spaces around  ")" '{"number":48,"description":"Before spaces around"}'
  check "the prompt closed" "$(PKEXEC_EXIT=126 code create x)" 130
  check "the password refused" "$(PKEXEC_EXIT=127 code create x)" 1
  check "a refused description asks nothing" "$(code create "$(printf 'x%.0s' {1..130})"):$(cat "$tmp/calls")" "65:"
fi
check "a wrong option" "$(code "$root/bin/karchy-snapshot-create" --all)" 2

# ---- karchy-snapshot-list, with a stand-in storage helper
cat >"$tmp/bin/karchy-settings-storage" <<'EOF'
#!/bin/bash
cat "$SNAPSHOTS"
EOF
chmod +x "$tmp/bin/karchy-settings-storage"
cat >"$tmp/snapshots" <<'EOF'
[{"number":1,"type":"single","date":1795600000,"pre":null,"description":"Before update: karchy 0.1.0rc21","important":true,"cleanup":"number"},
 {"number":2,"type":"pre","date":1795600100,"pre":null,"description":"pacman -S foo","important":false,"cleanup":"number"},
 {"number":3,"type":"post","date":1795600200,"pre":2,"description":"foo","important":false,"cleanup":"number"},
 {"number":4,"type":"single","date":1795600300,"pre":null,"description":"Before installing Lynx, WeeChat","important":false,"cleanup":"number"},
 {"number":5,"type":"single","date":1795600400,"pre":null,"description":"Before editing /etc/fstab","important":true,"cleanup":"number"}]
EOF
list() { PATH=$tmp/bin:$PATH SNAPSHOTS=$tmp/snapshots "$root/bin/karchy-snapshot-list" "$@"; }
check "list: newest first, no post" "$(list --json | jq -c '[.restorePoints[] | [.number, .kind, .important]]')" \
  '[[5,"manual",true],[4,"apps",false],[2,"package",false],[1,"update",true]]'
check "list: the lines" "$(TZ=UTC list | sed 's/  */ /g')" " 5 2026-11-25 09:53 Before editing /etc/fstab (important)
 4 2026-11-25 09:51 Before installing Lynx, WeeChat
 2 2026-11-25 09:48 pacman -S foo
 1 2026-11-25 09:46 Before update: karchy 0.1.0rc21 (important)"
echo null >"$tmp/snapshots"
check "list: may not ask" "$(list --json)" '{"restorePoints":null}'
check "list: may not ask, said" "$(code list)" 1

# ---- the machine migration, against a made-up /etc
migration=$(ls "$root"/migrations/machine/*-snapshot-restore-points.sh)
etc=$tmp/etc
mkdir -p "$etc"
sed -e "s|/etc/snapper/configs/root|$etc/snapper-root|; s|/etc/default/limine|$etc/limine|; s|/usr/lib/limine/limine-mutex|$etc/no-mutex|" \
  -e '/^(( EUID == 0 ))/d' "$migration" >"$tmp/migration.sh"
# snapper set-config, as it writes KEY="value"; limine-snapper-sync noted.
cat >"$tmp/bin/snapper" <<'EOF'
#!/bin/bash
echo "snapper $*" >>"$CALLS"
if [[ $* == *" list "* ]]; then printf '%s\n' number,type 0,single 1,pre 2,post 3,single; exit; fi
shift 3
for pair in "$@"; do
  key=${pair%%=*}
  if grep -q "^$key=" "$CONFIG"; then sed -i "s|^$key=.*|$key=\"${pair#*=}\"|" "$CONFIG"; else echo "$key=\"${pair#*=}\"" >>"$CONFIG"; fi
done
EOF
printf '#!/bin/bash\necho limine-snapper-sync >>"$CALLS"\n' >"$tmp/bin/limine-snapper-sync"
printf '#!/bin/bash\necho "limine-snapper-remove $*" >>"$CALLS"\n' >"$tmp/bin/limine-snapper-remove"
chmod +x "$tmp/bin/snapper" "$tmp/bin/limine-snapper-sync" "$tmp/bin/limine-snapper-remove"
migrate() {
  : >"$tmp/calls"
  PATH=$tmp/bin:$PATH CALLS=$tmp/calls CONFIG=$etc/snapper-root bash -euo pipefail "$tmp/migration.sh" >/dev/null
}
cp "$root/system/snapper/root" "$etc/new-template"
# The old template, as snapper copied it at install.
printf '%s\n' 'SUBVOLUME="/"' 'FSTYPE="btrfs"' 'NUMBER_CLEANUP="yes"' 'NUMBER_MIN_AGE="0"' 'NUMBER_LIMIT="5"' \
  'NUMBER_LIMIT_IMPORTANT="5"' 'TIMELINE_CREATE="no"' >"$etc/snapper-root"
printf '%s\n' 'ESP_PATH="/boot"' 'TARGET_OS_NAME="karchy"' >"$etc/limine"
migrate
values() { grep -E '^(NUMBER_MIN_AGE|NUMBER_LIMIT|NUMBER_LIMIT_IMPORTANT|FREE_LIMIT)=' "$1" | sort; }
check "old values become the template's" "$(values "$etc/snapper-root")" "$(values "$etc/new-template")"
check "the boot menu's lines" "$(tail -n 2 "$etc/limine")" 'EXCLUDE_SNAPSHOT_TYPES="post"
SNAPSHOT_FORMAT_CHOICE=8'
check "the menu rebuilt" "$(grep -c limine-snapper-sync "$tmp/calls")" 1
check "post entries taken out" "$(grep limine-snapper-remove "$tmp/calls")" "limine-snapper-remove 2"
# Again: nothing to change, nothing rebuilt.
cp "$etc/limine" "$etc/limine.before"
migrate
check "again: snapper untouched" "$(grep -c '^snapper' "$tmp/calls")" 0
check "again: no entry removed" "$(grep -c limine-snapper-remove "$tmp/calls")" 0
check "again: the boot menu file the same" "$(cmp -s "$etc/limine" "$etc/limine.before" && echo same)" same
check "again: not rebuilt" "$(grep -c limine-snapper-sync "$tmp/calls")" 0
# A person's own limits stay; only the old defaults move. A file without a
# last line break keeps its last line.
printf '%s\n' 'NUMBER_MIN_AGE="600"' 'NUMBER_LIMIT="20"' 'NUMBER_LIMIT_IMPORTANT="5"' 'FREE_LIMIT="0.1"' >"$etc/snapper-root"
printf '%s' 'ESP_PATH="/boot"' >"$etc/limine"
migrate
check "own limits stay" "$(values "$etc/snapper-root" | paste -sd' ')" 'FREE_LIMIT="0.1" NUMBER_LIMIT="20" NUMBER_LIMIT_IMPORTANT="5-10" NUMBER_MIN_AGE="600"'
check "no joined line" "$(head -n 2 "$etc/limine")" 'ESP_PATH="/boot"
EXCLUDE_SNAPSHOT_TYPES="post"'
# A format chosen by hand stays.
printf '%s\n' 'SNAPSHOT_FORMAT_CHOICE=7' >"$etc/limine"
migrate
check "own format stays" "$(grep -c SNAPSHOT_FORMAT_CHOICE "$etc/limine"):$(grep -c EXCLUDE_SNAPSHOT_TYPES "$etc/limine")" "1:1"
# Types chosen by hand stay, and their entries too.
printf '%s\n' 'EXCLUDE_SNAPSHOT_TYPES=""' >"$etc/limine"
migrate
check "own types stay" "$(grep -c EXCLUDE_SNAPSHOT_TYPES "$etc/limine"):$(grep -c limine-snapper-remove "$tmp/calls")" "1:0"

echo "restore points: $pass passed, $failures failed"
((failures == 0))
