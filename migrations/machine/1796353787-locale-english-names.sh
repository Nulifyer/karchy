# A regional format's dates and times use the month and day names of the
# person's language (D-287, D-339): each format in another language has a twin
# for LC_TIME, which locale-generate builds when someone picks a format. The
# formats picked before, on in /etc/locale.gen, get their English twin here
# (English is the language they were picked with); region-env.sh uses a twin
# at the next sign-in. A twin already there is left as it is.
[[ -x /usr/lib/karchy/locale-time-names && -r /etc/locale.gen ]] || exit 0
while read -r name charset _; do
  [[ $charset == UTF-8 && $name != en_* && $name != C.* ]] || continue
  variant=""
  [[ $name == *@* ]] && variant="-${name#*@}"
  [[ -f /usr/lib/locale/${name%%[.@]*}.utf8@english$variant/LC_TIME ]] && continue
  /usr/lib/karchy/locale-time-names "$name" en_US.UTF-8 || echo "Couldn't build $name with English names" >&2
done < <(grep -E '^[a-z]' /etc/locale.gen)
exit 0
