# The calendar's first day of the week is one setting of the person's, in
# Settings › Date & time (D-288), kept in ~/.config/karchy/region.conf as
# firstDay=. The clock panel's own (weekStartDay on the bar's karchy.clock
# entry in shell.json, set by clicking the calendar's "W") moves there, unless
# a first day is set there already, and leaves shell.json.
config=${XDG_CONFIG_HOME:-$HOME/.config}/karchy
shell=$config/shell.json
region=$config/region.conf
[[ -f $shell ]] || exit 0

# The first clock entry's day as the panel read it: a name, its first three
# letters, or 0 (Sunday) to 6.
day=$(jq -r '
  def days: ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"];
  [.bar.layout[]? | arrays | .[] | objects | select(.id == "karchy.clock" and has("weekStartDay")) | .weekStartDay][0]
  | if type == "number" then days[((. | round) % 7 + 7) % 7]
    elif type == "string" then
      (ascii_downcase | gsub("^\\s+|\\s+$"; "")) as $t
      | ([days[] | select(. == $t or .[0:3] == $t)][0]
         // ($t | tonumber? | days[((. | round) % 7 + 7) % 7]))
    else empty end // empty' "$shell" 2>/dev/null) || exit 0

# Written beside region.conf and moved over it, as karchy-settings-datetime
# writes it; a last line without its newline keeps its own line.
if [[ -n $day ]] && ! grep -q '^firstDay=' "$region" 2>/dev/null; then
  tmp=$(mktemp "$config/.region.conf.XXXXXX") || exit 1
  if {
    if [[ -s $region ]]; then
      cat "$region"
      [[ -z $(tail -c 1 "$region") ]] || echo
    else
      printf '# Settings › Date & time › Region (karchy-settings-datetime)\n'
    fi
    printf 'firstDay=%s\n' "$day"
  } >"$tmp"; then
    mv -f "$tmp" "$region"
  else
    rm -f "$tmp"
    exit 1
  fi
fi

if jq -e '[.bar.layout[]? | arrays | .[] | objects | select(.id == "karchy.clock" and has("weekStartDay"))] | length > 0' "$shell" >/dev/null 2>&1; then
  tmp=$(mktemp "$config/.shell.json.XXXXXX")
  if jq '.bar.layout |= with_entries(.value |= if type == "array" then map(if type == "object" and .id == "karchy.clock" then del(.weekStartDay) else . end) else . end)' "$shell" >"$tmp"; then
    mv -f "$tmp" "$shell"
  else
    rm -f "$tmp"
    exit 1
  fi
fi
