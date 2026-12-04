# karchy: each person's regional format (Settings › Date & time, D-287) for
# dates, times, numbers, money, measurement and paper size, as GNOME sets
# them; the language (LANG) stays as it is. Sourced by uwsm's env and
# /etc/profile.d/karchy.sh, so the desktop session, a text console, SSH, and
# every app the shell starts (through a login shell) read the format as it is
# now. A format this computer hasn't compiled is left out rather than leaving
# glibc to fall back to C. KARCHY_REGION remembers what was set here, so
# going back to the default undoes only that, never a variable of the
# person's own. Installed as /usr/lib/karchy/region-env.sh.
karchy_region_file="${XDG_CONFIG_HOME:-$HOME/.config}/karchy/region.conf"
karchy_region=""
if [ -r "$karchy_region_file" ]; then
  karchy_region=$(sed -n 's/^format=\([A-Za-z0-9_.@-]*\)$/\1/p' "$karchy_region_file" | tail -n 1)
  if [ -n "$karchy_region" ] && [ "$(LC_ALL="$karchy_region" locale charmap 2>/dev/null)" != UTF-8 ]; then
    karchy_region=""
  fi
fi
if [ -n "$karchy_region" ]; then
  export LC_TIME="$karchy_region" LC_NUMERIC="$karchy_region" LC_MONETARY="$karchy_region" \
    LC_MEASUREMENT="$karchy_region" LC_PAPER="$karchy_region" KARCHY_REGION="$karchy_region"
elif [ -n "${KARCHY_REGION:-}" ]; then
  [ "${LC_TIME:-}" = "$KARCHY_REGION" ] && unset LC_TIME
  [ "${LC_NUMERIC:-}" = "$KARCHY_REGION" ] && unset LC_NUMERIC
  [ "${LC_MONETARY:-}" = "$KARCHY_REGION" ] && unset LC_MONETARY
  [ "${LC_MEASUREMENT:-}" = "$KARCHY_REGION" ] && unset LC_MEASUREMENT
  [ "${LC_PAPER:-}" = "$KARCHY_REGION" ] && unset LC_PAPER
  unset KARCHY_REGION
fi
unset karchy_region karchy_region_file
