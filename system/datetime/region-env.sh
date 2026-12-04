# karchy: each person's regional format (Settings › Date & time, D-287) for
# dates, times, numbers, money, measurement and paper size, as GNOME sets
# them; the language (LANG) stays as it is. Sourced by uwsm's env and
# /etc/profile.d/karchy.sh, so the desktop session, a text console, SSH, and
# every app the shell starts (through a login shell) read the format as it is
# now. A format this computer hasn't compiled is left out rather than leaving
# glibc to fall back to C. Dates and times (LC_TIME) are the format's with the
# month and day names of the person's language (D-339, `karchy-language`):
# its twin "<ll_TT>.UTF-8@<language>" ("de_DE.UTF-8@english",
# "sr_RS.UTF-8@english-latin" for sr_RS@latin), which
# /usr/lib/karchy/locale-time-names builds when the format is added or the
# language changes; a format in the language already has those names and no
# twin. Where the twin doesn't work, the format itself (glibc doesn't fall
# back from a missing one, and a program would take C for everything).
# KARCHY_REGION remembers what was set here, so going back to the default
# undoes only that, never a variable of the person's own. Installed as
# /usr/lib/karchy/region-env.sh.
karchy_region_file="${XDG_CONFIG_HOME:-$HOME/.config}/karchy/region.conf"
karchy_region=""
if [ -r "$karchy_region_file" ]; then
  karchy_region=$(sed -n 's/^format=\([A-Za-z0-9_.@-]*\)$/\1/p' "$karchy_region_file" | tail -n 1)
  if [ -n "$karchy_region" ] && [ "$(LC_ALL="$karchy_region" locale charmap 2>/dev/null)" != UTF-8 ]; then
    karchy_region=""
  fi
fi
# karchy_names: the twin of format $1 with the language's names, or nothing
# when the format is in the language already (en_GB with English). The
# language's word is asked only then; without karchy-language, English.
karchy_twin() {
  karchy_names=""
  karchy_language=$(karchy-language locale 2>/dev/null) || karchy_language=""
  [ -n "$karchy_language" ] || karchy_language=en_US.UTF-8
  karchy_variant=""
  case $1 in *@*) karchy_variant="@${1#*@}" ;; esac
  karchy_language_variant=""
  case $karchy_language in *@*) karchy_language_variant="@${karchy_language#*@}" ;; esac
  [ "${1%%[_.@]*}$karchy_variant" = "${karchy_language%%[_.@]*}$karchy_language_variant" ] && return 0
  karchy_word=$(karchy-language names 2>/dev/null) || karchy_word=""
  [ -n "$karchy_word" ] || karchy_word=english
  karchy_names="${1%%[.@]*}.UTF-8@$karchy_word"
  # sr_RS@latin's twin is sr_RS.UTF-8@english-latin.
  [ -z "$karchy_variant" ] || karchy_names="$karchy_names-${1#*@}"
}
if [ -n "$karchy_region" ]; then
  karchy_time="$karchy_region"
  karchy_twin "$karchy_region"
  # Asked with nothing else set, so another variable naming a locale this
  # computer lacks doesn't hide a twin that works.
  if [ -n "$karchy_names" ] && [ -z "$(env -i PATH=/usr/bin:/bin LC_TIME="$karchy_names" locale 2>&1 >/dev/null)" ]; then
    karchy_time="$karchy_names"
  fi
  export LC_TIME="$karchy_time" LC_NUMERIC="$karchy_region" LC_MONETARY="$karchy_region" \
    LC_MEASUREMENT="$karchy_region" LC_PAPER="$karchy_region" KARCHY_REGION="$karchy_region"
elif [ -n "${KARCHY_REGION:-}" ]; then
  karchy_twin "$KARCHY_REGION"
  if [ "${LC_TIME:-}" = "$KARCHY_REGION" ] || { [ -n "$karchy_names" ] && [ "${LC_TIME:-}" = "$karchy_names" ]; }; then
    unset LC_TIME
  fi
  [ "${LC_NUMERIC:-}" = "$KARCHY_REGION" ] && unset LC_NUMERIC
  [ "${LC_MONETARY:-}" = "$KARCHY_REGION" ] && unset LC_MONETARY
  [ "${LC_MEASUREMENT:-}" = "$KARCHY_REGION" ] && unset LC_MEASUREMENT
  [ "${LC_PAPER:-}" = "$KARCHY_REGION" ] && unset LC_PAPER
  unset KARCHY_REGION
fi
unset -f karchy_twin
unset karchy_region karchy_region_file karchy_time karchy_names karchy_language karchy_language_variant \
  karchy_variant karchy_word
