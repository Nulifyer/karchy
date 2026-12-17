#!/bin/bash
# Files karchy's commands open by a fixed name are in a folder only this
# person can use: karchy-runtime-dir gives the session's runtime folder, or a
# folder of the person's own in the temp folder, and refuses one that is a
# link, somebody else's or open to others. The menu picker's answer files are
# in a private folder made for that one run and gone after it. The scripts run
# for real, with a stand-in for the shell.
# Usage: tests/private-files.sh [checkout]   (default: this checkout)
root=${1:-$(cd "$(dirname "$0")/.." && pwd)}
fails=0
ok() { echo "ok   $1"; }
bad() { echo "FAIL $1"; fails=1; }
check() {
  local name=$1 want=$2 got=$3
  if [[ $got == "$want" ]]; then ok "$name"; else bad "$name: got [$got], want [$want]"; fi
}

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work"/{bin,state,tmp,elsewhere}
mkdir -m 700 "$work/run"
export KARCHY_PATH=$root STATE=$work/state TMPDIR=$work/tmp
export PATH="$work/bin:$root/bin:/usr/bin:/bin" LANG=C.UTF-8 LC_ALL=C.UTF-8 LANGUAGE=en
umask 022
own=$work/tmp/karchy-$EUID

# --- karchy-runtime-dir ---
out=$(XDG_RUNTIME_DIR=$work/run karchy-runtime-dir); status=$?
check "the session's runtime folder is the one" "0 $work/run" "$status $out"

out=$(env -u XDG_RUNTIME_DIR karchy-runtime-dir); status=$?
check "no runtime folder: a folder of the person's own in the temp folder" "0 $own" "$status $out"
check "no runtime folder: that folder is the person's alone" 700 "$(stat -c %a "$own" 2>/dev/null)"
out=$(env -u XDG_RUNTIME_DIR karchy-runtime-dir); status=$?
check "no runtime folder: the same folder the next time" "0 $own" "$status $out"

rmdir "$own"
ln -s "$work/elsewhere" "$own"
out=$(env -u XDG_RUNTIME_DIR karchy-runtime-dir); status=$?
check "a link put where the folder goes is refused" "1 " "$status $out"
rm "$own"

: >"$own"
out=$(env -u XDG_RUNTIME_DIR karchy-runtime-dir); status=$?
check "a file put where the folder goes is refused" "1 " "$status $out"
rm "$own"

mkdir -m 777 "$own"
out=$(env -u XDG_RUNTIME_DIR karchy-runtime-dir); status=$?
check "a folder others can write to is refused" "1 " "$status $out"
rmdir "$own"

chmod 770 "$work/run"
out=$(XDG_RUNTIME_DIR=$work/run karchy-runtime-dir); status=$?
check "a runtime folder a group can write to is refused" "1 " "$status $out"
chmod 700 "$work/run"

# --- karchy-menu-select ---
# The shell's part: note where the answer is wanted, give it, and say done.
cat >"$work/bin/karchy-shell" <<'STUB'
#!/bin/bash
selection=$(jq -r .selectionFile <<<"$4")
done_file=$(jq -r .doneFile <<<"$4")
folder=${selection%/*}
{
  echo "folder $folder"
  echo "same $([[ ${done_file%/*} == "$folder" ]] && echo yes || echo no)"
  echo "mode $(stat -c %a "$folder")"
  echo "done-before $([[ -e $done_file ]] && echo yes || echo no)"
} >"$STATE/picker"
printf 'png\n' >"$selection"
: >"$done_file"
STUB
chmod 755 "$work/bin/karchy-shell"

out=$(karchy-menu-select Format jpg png 2>&1); status=$?
check "the picker returns the choice" "0 png" "$status $out"
folder=$(sed -n 's/^folder //p' "$STATE/picker")
check "the picker's two files are in one folder" yes "$(sed -n 's/^same //p' "$STATE/picker")"
check "the picker's folder is the person's alone" 700 "$(sed -n 's/^mode //p' "$STATE/picker")"
check "the picker's folder is made for the run, not the temp folder itself" no "$([[ $folder == "$work/tmp" ]] && echo yes || echo no)"
check "nothing says done before the shell does" no "$(sed -n 's/^done-before //p' "$STATE/picker")"
check "the picker's folder is gone afterwards" gone "$([[ -e $folder ]] && echo kept || echo gone)"

(( fails == 0 )) && echo "private-files: all as expected"
exit "$fails"
