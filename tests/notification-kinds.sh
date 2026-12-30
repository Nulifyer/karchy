#!/bin/bash
# What karchy says is a toast or a notification (D-386): a low-urgency
# notification of karchy's own is neither, as it pops up like a notification
# and is lost like a toast. Also that karchy-toast hands its words on whole
# and never fails its caller.
# Usage: tests/notification-kinds.sh [repo root]
set -uo pipefail
root=$(realpath "${1:-.}")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
pass=0 failures=0
check() { if [[ $2 == "$3" ]]; then pass=$((pass + 1)); else failures=$((failures + 1)); echo "FAIL: $1: got [$2] want [$3]"; fi; }

# The command may go on over several lines, joined by a backslash, or be an
# argument list in QML.
low_ones() {
  find "$@" -type f -print0 | xargs -0 perl -0ne '
    s/\\\n\s*/ /g;
    while (/(karchy-notification-send[^\n;|]*?["\s](?:-u|--urgency)[="\s,]+low\b[^\n]*)/g) { print "$ARGV: $1\n" }'
}
printf 'karchy-notification-send -g copy \\\n  -u low "Hi"\n["karchy-notification-send", "-u", "low", "Hi"]\nkarchy-notification-send -u normal low\n' >"$tmp/sample"
check "the search finds both ways of writing it" "$(low_ones "$tmp/sample" | wc -l)" "2"
check "karchy sends no low-urgency notification: make it a toast, or let it wait in the panel" \
  "$(cd "$root" && low_ones bin shell default/hypr karchy system install | grep -v '^bin/karchy-notification-send:')" ""

mkdir "$tmp/bin"
printf '#!/bin/bash\nprintf "%%s|" "$@" >%q\nexit 1\n' "$tmp/osd" >"$tmp/bin/karchy-osd"
chmod +x "$tmp/bin/karchy-osd"
PATH="$tmp/bin:$PATH" "$root/bin/karchy-toast" -g copy "Path copied"
check "a toast without a shell doesn't fail its caller" "$?" "0"
check "its icon and words go on whole" "$(cat "$tmp/osd")" "-i|copy|-m|Path copied|"
PATH="$tmp/bin:$PATH" "$root/bin/karchy-toast" "Title" "Body" 2>/dev/null
check "a toast is one line: a second text is refused" "$?" "1"

echo "notification-kinds: $pass passed, $failures failed"
((failures == 0))
