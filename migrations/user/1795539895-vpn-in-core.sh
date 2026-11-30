# The VPN is part of karchy (D-156), and the karchy-vpn add-on's shield in
# the bar is gone: the network icon shows the VPN, and its panel has the
# details. Its place in the person's bar layout goes too. The add-on package
# itself is the machine's part (machine/1795539895-vpn-in-core.sh).
config=${XDG_CONFIG_HOME:-$HOME/.config}/karchy/shell.json
if [[ -f $config ]] &&
  jq -e '[.bar.layout // {} | .[] | arrays | .[] | select((.id? // .) == "karchy.vpn")] | length > 0' "$config" >/dev/null 2>&1; then
  tmp=$(mktemp "$config.XXXXXX")
  jq '.bar.layout |= with_entries(if (.value | type) == "array" then .value |= map(select((.id? // .) != "karchy.vpn")) else . end)' \
    "$config" >"$tmp"
  mv -f "$tmp" "$config"
fi
