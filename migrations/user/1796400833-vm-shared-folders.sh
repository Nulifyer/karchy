# A VM shares any number of host folders (D-335), each a line in its vm.conf:
#   folder=<name>|<rw|ro>|<mount point in the guest, or empty>|<host folder>
# The one shared folder of before (share=, share_readonly=) becomes the folder
# "share", the 9p tag it had, so a guest that mounts it by that tag still
# does. karchy vm reads the old lines too; this keeps the files in one form.
for conf in "$HOME"/VMs/*/vm.conf; do
  [[ -f $conf ]] || continue
  grep -q '^share\(_readonly\)\?=' "$conf" || continue
  share=$(sed -n 's/^share=//p' "$conf" | tail -n 1)
  readonly=$(sed -n 's/^share_readonly=//p' "$conf" | tail -n 1)
  mode=rw
  [[ $readonly == yes ]] && mode=ro
  {
    grep -v '^share\(_readonly\)\?=' "$conf" || true
    if [[ -n $share ]] && ! grep -q '^folder=share|' "$conf"; then
      echo "folder=share|$mode||$share"
    fi
  } >"$conf.new"
  mv "$conf.new" "$conf"
done
exit 0
