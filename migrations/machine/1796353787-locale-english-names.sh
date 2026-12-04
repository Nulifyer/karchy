# A regional format's dates and times use English month and day names
# (D-287): each format in another language has a twin for LC_TIME, which
# locale-generate builds when someone picks a format. The formats picked
# before, on in /etc/locale.gen, get theirs here; region-env.sh uses a twin at
# the next sign-in. A twin already there is left as it is.
[[ -x /usr/lib/karchy/locale-english-names && -r /etc/locale.gen ]] || exit 0
while read -r name charset _; do
  [[ $charset == UTF-8 && $name != en_* && $name != C.* ]] || continue
  variant=""
  [[ $name == *@* ]] && variant="-${name#*@}"
  [[ -f /usr/lib/locale/${name%%[.@]*}.utf8@english$variant/LC_TIME ]] && continue
  /usr/lib/karchy/locale-english-names "$name" || echo "Couldn't build $name with English names" >&2
done < <(grep -E '^[a-z]' /etc/locale.gen)
exit 0
