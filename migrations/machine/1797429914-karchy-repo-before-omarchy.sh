# pacman takes a package from the first repository in pacman.conf that has
# its name, and [karchy] came after [omarchy], so a package in [omarchy]
# named as one of karchy's would be installed in its place. The [karchy]
# section, with the comment lines just above it, moves to just above
# [omarchy] and its comments, as a fresh install writes it.
# A file already in that order, or without one of the two sections, is left
# as it is. Anything unexpected (a section there twice, a link, a file
# pacman-conf can't read, a result that lists other repositories or other
# lines than the file had) leaves the file as it was, with a line that says
# so, and the update goes on. The new file is checked with pacman-conf
# before it takes the old one's place, in one rename.
conf=/etc/pacman.conf
leave() {
  echo "$conf wasn't changed ($1): [karchy] stays after [omarchy]." >&2
  exit 0
}
[[ -e $conf ]] || exit 0
[[ -f $conf && ! -L $conf ]] || leave "it isn't a plain file"

header='^[[:space:]]*\[([^]]+)\][[:space:]]*$'
is_comment() { [[ $1 =~ ^[[:space:]]*# ]]; }
is_blank() { [[ $1 =~ ^[[:space:]]*$ ]]; }

mapfile -t lines <"$conf"
headers=() karchy=() omarchy=()
for i in "${!lines[@]}"; do
  [[ ${lines[i]} =~ $header ]] || continue
  headers+=("$i")
  case ${BASH_REMATCH[1]} in
    karchy) karchy+=("$i") ;;
    omarchy) omarchy+=("$i") ;;
  esac
done
((${#karchy[@]} > 0 && ${#omarchy[@]} > 0)) || exit 0
((${#karchy[@]} == 1 && ${#omarchy[@]} == 1)) || leave "it has [karchy] or [omarchy] more than once"
k=${karchy[0]} o=${omarchy[0]}
((k > o)) || exit 0

before=$(pacman-conf --config "$conf" --repo-list) || leave "pacman-conf can't read it"
expected=()
while IFS= read -r repo; do
  [[ $repo == karchy ]] && continue
  [[ $repo == omarchy ]] && expected+=(karchy)
  expected+=("$repo")
done <<<"$before"
[[ $(grep -cx karchy <<<"$before") == 1 && $(grep -cx omarchy <<<"$before") == 1 ]] ||
  leave "pacman-conf doesn't list [karchy] and [omarchy] once each"

# The section: the comment lines just above its header, the header, and its
# lines up to the next section's, less the blank and comment lines just above
# that one (they are the next section's).
start=$k
while ((start > o + 1)) && is_comment "${lines[start - 1]}"; do start=$((start - 1)); done
end=${#lines[@]}
for i in "${headers[@]}"; do
  if ((i > k)); then
    end=$i
    break
  fi
done
while ((end - 1 > k)) && { is_comment "${lines[end - 1]}" || is_blank "${lines[end - 1]}"; }; do end=$((end - 1)); done
# The blank line that set it apart goes with it.
cut=$start
if ((start - 1 > o)) && is_blank "${lines[start - 1]}"; then cut=$((start - 1)); fi
# It goes above [omarchy]'s comment lines, set apart by a blank line in the
# file's own line ending.
at=$o
while ((at > 0)) && is_comment "${lines[at - 1]}"; do at=$((at - 1)); done
blank=""
[[ ${lines[k]} == *$'\r' ]] && blank=$'\r'
new=("${lines[@]:0:at}" "${lines[@]:start:end-start}" "$blank" "${lines[@]:at:cut-at}" "${lines[@]:end}")

nonblank() { printf '%s\n' "$@" | grep -v '^[[:space:]]*$' | LC_ALL=C sort; }
[[ $(nonblank "${lines[@]}") == "$(nonblank "${new[@]}")" ]] || leave "the moved file wouldn't have the same lines"

tmp=$(mktemp "$conf.karchy-XXXXXX") || leave "no temporary file beside it"
trap 'rm -f "$tmp"' EXIT
printf '%s\n' "${new[@]}" >"$tmp" || leave "the new file couldn't be written"
chmod --reference="$conf" "$tmp" || leave "the new file couldn't get its mode"
chown --reference="$conf" "$tmp" || leave "the new file couldn't get its owner"
after=$(pacman-conf --config "$tmp" --repo-list) || leave "pacman-conf can't read the new file"
[[ $after == "$(printf '%s\n' "${expected[@]}")" ]] || leave "the new file lists the repositories differently"
mv -f "$tmp" "$conf" || leave "the new file couldn't take its place"
