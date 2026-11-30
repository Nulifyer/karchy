# Files extracts archives itself (D-208), and an update removes xarchiver
# unless the person installed it themselves. An archive default of
# xarchiver's in this person's own mimeapps.list (Settings › Default apps, or
# xarchiver's own choice) would keep archives opening in an app that is gone:
# those lines go, and karchy's default, Files, applies. An xarchiver
# installed on purpose keeps its defaults.
list=${XDG_CONFIG_HOME:-$HOME/.config}/mimeapps.list
[[ -f $list ]] || exit 0
if pacman -Qqe xarchiver >/dev/null 2>&1; then
  exit 0
fi
grep -q '^[^=]*=xarchiver\.desktop;\?$' "$list" || exit 0
sed -i '/^[^=]*=xarchiver\.desktop;\?$/d' "$list"
