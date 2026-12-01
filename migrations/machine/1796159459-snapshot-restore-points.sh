# Restore points (D-223) on a computer installed before them. karchy update
# and Quick install now take one restore point each and skip snap-pac, so
# snapper keeps by ranges and free space, and the boot menu lists restore
# points by date and description, without snap-pac's "post" snapshots.
#  - /etc/snapper/configs/root (snapper made it from karchy's template at
#    install): each value that is still the old template's (NUMBER_LIMIT 5,
#    NUMBER_LIMIT_IMPORTANT 5, NUMBER_MIN_AGE 0, no FREE_LIMIT line) becomes
#    the new one; a value someone changed stays.
#  - /etc/default/limine (written by the installer): EXCLUDE_SNAPSHOT_TYPES
#    and SNAPSHOT_FORMAT_CHOICE are added unless the file has them already,
#    under the boot partition's lock (limine-snapper-sync rewrote limine.conf
#    behind a migration once, D-186); then the menu's snapshot entries are
#    written again in the new form, and the entries of the "post" snapshots
#    already there are taken out of the menu (limine-snapper-sync leaves out
#    only new ones; the snapshots themselves stay for snapper's cleanup).
(( EUID == 0 )) || { echo "not root: nothing changed"; exit 0; }

config=/etc/snapper/configs/root
if [[ -f $config ]]; then
  # The value of KEY as snapper writes it (KEY="value"), last one wins.
  value() { sed -n "s/^$1=\"\{0,1\}\([^\"]*\)\"\{0,1\}[[:space:]]*\$/\1/p" "$config" | tail -n 1; }
  changes=()
  [[ $(value NUMBER_LIMIT) == 5 ]] && changes+=(NUMBER_LIMIT=4-10)
  [[ $(value NUMBER_LIMIT_IMPORTANT) == 5 ]] && changes+=(NUMBER_LIMIT_IMPORTANT=5-10)
  [[ $(value NUMBER_MIN_AGE) == 0 ]] && changes+=(NUMBER_MIN_AGE=1800)
  grep -q '^FREE_LIMIT=' "$config" || changes+=(FREE_LIMIT=0.2)
  if ((${#changes[@]})); then
    snapper -c root set-config "${changes[@]}"
    echo "snapper: ${changes[*]}"
  else
    echo "snapper: the limits are already set"
  fi
else
  echo "$config not found: no snapshots on this computer"
fi

limine=/etc/default/limine
[[ -f $limine ]] || { echo "$limine not found: not a karchy boot setup"; exit 0; }
mutex=/usr/lib/limine/limine-mutex
locked=0
if [[ -f $mutex ]]; then
  # shellcheck source=/dev/null
  source "$mutex"
  mutex_lock "karchy-migration" 120 || { echo "the boot partition stayed busy"; exit 1; }
  locked=1
fi
added=()
grep -q '^[[:space:]]*EXCLUDE_SNAPSHOT_TYPES=' "$limine" || added+=('EXCLUDE_SNAPSHOT_TYPES="post"')
grep -q '^[[:space:]]*SNAPSHOT_FORMAT_CHOICE=' "$limine" || added+=('SNAPSHOT_FORMAT_CHOICE=8')
if ((${#added[@]})); then
  # A file that doesn't end in a line break would join the first line to its
  # last one.
  [[ -z $(tail -c 1 "$limine") ]] || echo >>"$limine"
  printf '%s\n' "${added[@]}" >>"$limine"
  echo "boot menu: ${added[*]}"
else
  echo "boot menu: already set"
fi
if ((locked)); then
  mutex_unlock
  exec 200>&-
fi
# These take the lock themselves.
if ((${#added[@]})) && command -v limine-snapper-sync >/dev/null; then
  limine-snapper-sync
  if [[ ${added[*]} == *EXCLUDE_SNAPSHOT_TYPES* ]] && command -v limine-snapper-remove >/dev/null; then
    while IFS=, read -r number type; do
      [[ $type == post && $number =~ ^[0-9]+$ ]] || continue
      limine-snapper-remove "$number" </dev/null >/dev/null 2>&1 || echo "boot menu: the entry of snapshot $number stays"
    done < <(snapper --csvout -c root list --columns number,type 2>/dev/null | tail -n +2)
  fi
fi
