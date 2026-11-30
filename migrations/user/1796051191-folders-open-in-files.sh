# Files replaces Thunar as karchy's file manager (D-201), and an update
# removes Thunar unless the person installed it themselves. A folder default
# of Thunar's in this person's own mimeapps.list (written by Thunar's "Set
# Default Application" or by Settings › Default apps) would keep folders
# opening in an app that is gone: that line goes, and karchy's default,
# Files, applies. A Thunar installed on purpose keeps its default.
list=${XDG_CONFIG_HOME:-$HOME/.config}/mimeapps.list
[[ -f $list ]] || exit 0
if pacman -Qqe thunar >/dev/null 2>&1; then
  exit 0
fi
grep -q '^inode/directory=thunar\.desktop;\?$' "$list" || exit 0
sed -i '/^inode\/directory=thunar\.desktop;\?$/d' "$list"
