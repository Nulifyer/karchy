#!/bin/bash
# Memory Saver in Chromium-family browsers on a computer with 8 GB of memory
# or less: /usr/lib/karchy/browser-memory-policy (system/browser), run for
# real as this user over a made-up /proc/meminfo and a made-up /etc.
#
#   - with 8 GB or less it writes the policy into each browser's
#     managed-policy folder that exists, and makes no folder
#   - with more it removes the file, so more memory gives the choice back
#   - a file that is already right is left untouched, other files in the
#     folder (the theme's colour) always are, and a link under its name is
#     replaced, never followed
#   - a memory size it can't read changes nothing, and it never fails
#   - the pacman hook and the migration that run it, and where the package
#     puts it
#
# As root it ignores the made-up files: tests/root-helpers.sh.
# Usage: tests/browser-memory-policy.sh
set -u
root=$(cd "$(dirname "$0")/.." && pwd)
command -v jq >/dev/null || { echo "browser-memory-policy: jq is needed"; exit 2; }

sandbox=$(mktemp -d)
trap 'rm -rf "$sandbox"' EXIT
helper=$root/system/browser/browser-memory-policy
brave=etc/brave/policies/managed chromium=etc/chromium/policies/managed chrome=etc/opt/chrome/policies/managed
name=karchy-low-memory.json

failed=0
check() { # check <what> <got> <want>
  [[ $2 == "$3" ]] && return
  echo "FAIL: $1: got [$2], want [$3]"
  failed=1
}

# computer NAME KIB: the helper's exit status on a computer of its own with
# that much memory (or that line for /proc/meminfo, when it isn't a number).
computer() {
  local machine=$sandbox/$1
  mkdir -p "$machine"
  if [[ $2 =~ ^[0-9]+$ ]]; then
    printf 'MemTotal:       %s kB\nMemFree:          123456 kB\n' "$2" >"$machine/meminfo"
  else
    printf '%s\n' "$2" >"$machine/meminfo"
  fi
  KARCHY_BROWSER_MEMINFO=$machine/meminfo KARCHY_BROWSER_POLICY_ROOT=$machine "$helper" >/dev/null 2>&1
  echo $?
}
folders() { local dir; for dir in "${@:2}"; do mkdir -p "$sandbox/$1/$dir"; done; }
has() { [[ -e $sandbox/$1/$2/$name || -L $sandbox/$1/$2/$name ]] && echo yes || echo no; }

# ---- 8 GB or less

folders small "$brave" "$chromium"
echo '{"BrowserThemeColor": "#1c2027"}' >"$sandbox/small/$brave/color.json"
check "8 GB: it runs" "$(computer small 8000000)" 0
check "the policy is in each browser's folder that exists" "$(has small "$brave") $(has small "$chromium")" "yes yes"
check "it turns Memory Saver on, balanced" \
  "$(jq -c . "$sandbox/small/$brave/$name")" '{"HighEfficiencyModeEnabled":true,"MemorySaverModeSavings":1}'
check "anyone reads it, only its owner writes it" "$(stat -c %a "$sandbox/small/$brave/$name")" 644
check "no folder is made for a browser without one" "$([[ -e $sandbox/small/etc/opt ]] && echo made || echo none)" none
check "the theme's colour beside it is as it was" "$(cat "$sandbox/small/$brave/color.json")" '{"BrowserThemeColor": "#1c2027"}'
check "nothing is left beside it" "$(find "$sandbox/small/$brave" -mindepth 1 | wc -l)" 2
before=$(stat -c '%i %Y' "$sandbox/small/$brave/$name")
computer small 8000000 >/dev/null
check "a file that is right is left untouched" "$(stat -c '%i %Y' "$sandbox/small/$brave/$name")" "$before"
echo '{"HighEfficiencyModeEnabled": false}' >"$sandbox/small/$brave/$name"
computer small 8000000 >/dev/null
check "one that was changed is written again" "$(jq -c .HighEfficiencyModeEnabled "$sandbox/small/$brave/$name")" true

folders edge "$chrome"
check "exactly 9 GiB: the policy" "$(computer edge 9437184) $(has edge "$chrome")" "0 yes"
check "a kilobyte more: none" "$(computer edge 9437185) $(has edge "$chrome")" "0 no"

# ---- more memory

folders large "$brave"
check "16 GB: no policy" "$(computer large 16000000) $(has large "$brave")" "0 no"
computer small 12000000 >/dev/null
check "a computer given more memory: the policy is removed" "$(has small "$brave") $(has small "$chromium")" "no no"
check "and the theme's colour stays" "$(cat "$sandbox/small/$brave/color.json")" '{"BrowserThemeColor": "#1c2027"}'

# ---- links, and what can't be read

folders linked "$brave"
echo kept >"$sandbox/linked/elsewhere"
ln -s "$sandbox/linked/elsewhere" "$sandbox/linked/$brave/$name"
computer linked 8000000 >/dev/null
check "a link under its name is replaced by the file" "$([[ -L $sandbox/linked/$brave/$name ]] && echo link || echo file)" file
check "and what it pointed at is as it was" "$(cat "$sandbox/linked/elsewhere")" kept
ln -sf "$sandbox/linked/elsewhere" "$sandbox/linked/$brave/$name"
computer linked 16000000 >/dev/null
check "with more memory a link under its name is removed, not followed" \
  "$(has linked "$brave") $(cat "$sandbox/linked/elsewhere")" "no kept"

mkdir -p "$sandbox/folder/real" "$sandbox/folder/etc/brave/policies"
ln -s "$sandbox/folder/real" "$sandbox/folder/$brave"
check "a policy folder that is a link is left alone" \
  "$(computer folder 8000000) $(find "$sandbox/folder/real" -mindepth 1 | wc -l)" "0 0"

folders unread "$brave" "$chromium"
computer unread 8000000 >/dev/null
rm "$sandbox/unread/$chromium/$name"
for line in "MemTotal:       lots kB" "not meminfo" "MemTotal:       0 kB" ""; do
  check "memory it can't read ('$line'): it still ends well" "$(computer unread "$line")" 0
  check "and nothing is written or removed" "$(has unread "$brave") $(has unread "$chromium")" "yes no"
done
rm "$sandbox/unread/meminfo"
check "no meminfo at all: the same" \
  "$(KARCHY_BROWSER_MEMINFO=$sandbox/unread/meminfo KARCHY_BROWSER_POLICY_ROOT=$sandbox/unread "$helper" >/dev/null 2>&1; echo $?) $(has unread "$brave")" "0 yes"

folders locked "$brave"
chmod 555 "$sandbox/locked/$brave"
check "a folder that can't be written to: it still ends well" "$(computer locked 8000000) $(has locked "$brave")" "0 no"
chmod 755 "$sandbox/locked/$brave"

# ---- what runs it, and where it is installed

hook=$root/system/pacman/settings-hooks/20-karchy-browser-memory.hook
installed=/usr/lib/karchy/browser-memory-policy
check "pacman runs it after karchy-settings is installed or updated" \
  "$(grep -v '^#' "$hook" | grep -E '^(Operation|Type|Target|When|Exec) ' | paste -sd'|')" \
  "Operation = Install|Operation = Upgrade|Type = Package|Target = karchy-settings|When = PostTransaction|Exec = $installed"
pkgbuild=$root/packaging/pkgbuilds/karchy-settings/PKGBUILD
check "the package puts it where the hook runs it" \
  "$(grep -c "install -Dm755 browser/browser-memory-policy \"\$pkgdir$installed\"" "$pkgbuild")" 1
check "and makes Brave's policy folder" "$(grep -c "install -d -m 755 \"\$pkgdir/$brave\"" "$pkgbuild")" 1
migration=$(find "$root/migrations/machine" -name '*-browser-memory-saver.sh')
check "the migration runs it once for a computer that has it already" \
  "$(grep -v '^#' "$migration" | paste -sd'|')" "[[ -x $installed ]] || exit 0|$installed"

((failed == 0)) && echo "browser-memory-policy: ok"
exit $failed
