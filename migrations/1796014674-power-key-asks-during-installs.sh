# The power key's Sleep and Hibernate, chosen in Settings › Power, ran
# systemctl straight from ~/.local/state/karchy/hypr/power.lua, so while an
# update or install ran logind refused them without a word. They now go
# through karchy-system, which asks first, as the power menu does (D-194,
# D-196). Only those two lines change; Shut down already went through it.
file="${XDG_STATE_HOME:-$HOME/.local/state}/karchy/hypr/power.lua"

[[ -f $file ]] || { echo "no power key choice"; exit 0; }

new=$(sed -e 's/"systemctl sleep"/"karchy-system sleep"/' \
  -e 's/"systemctl hibernate"/"karchy-system hibernate"/' "$file")

if [[ $new == "$(cat "$file")" ]]; then
  echo "nothing to change"
  exit 0
fi

tmp=$(mktemp "$(dirname "$file")/.power.lua.XXXXXX")
printf '%s\n' "$new" >"$tmp"
chmod 644 "$tmp"
mv "$tmp" "$file"
echo "power key goes through karchy-system"

if [[ -n ${HYPRLAND_INSTANCE_SIGNATURE:-} ]]; then
  hyprctl reload >/dev/null 2>&1 || true
fi
