# The shell opens plugged-in drives and says so itself (D-208); udiskie is
# retired. Its notifications came as the app "udiskie", the shell's come as
# "karchy-drives": a choice made for udiskie's in Settings › Notifications
# (silent, or off) carries over. A udiskie still running from before the
# update would open each drive a second time and say so in its own words
# until the next sign-in, so it stops now.
pkill -u "$(id -u)" -x udiskie 2>/dev/null || true
rules=$HOME/.config/karchy/notifications.json
[[ -f $rules ]] || exit 0
jq -e '(.apps // {}) | has("app:udiskie") and (has("app:karchy-drives") | not)' "$rules" >/dev/null 2>&1 || exit 0
tmp=$(mktemp "$rules.XXXXXX")
if jq '.apps["app:karchy-drives"] = .apps["app:udiskie"]' "$rules" >"$tmp"; then
  mv -f -- "$tmp" "$rules"
else
  rm -f -- "$tmp"
fi
