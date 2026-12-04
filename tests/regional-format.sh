#!/bin/bash
# Each person's regional format and first day of the week (D-287, D-288) and
# its month and day names, which follow the language (D-339):
# karchy-settings-datetime's formats, format, first-day and apply, the root
# helpers system/datetime/locale-generate that adds a format to the computer
# and locale-time-names that builds its twin with the language's names, the
# session's environment (system/datetime/region-env.sh), a language change
# (karchy-language), and the person's migration that moves the calendar's
# old first day.
# Usage: tests/regional-format.sh
#
# Runs as an ordinary user and changes nothing on the machine: everything
# happens in a user namespace where this user plays root, with a made-up
# /etc (its own locale.gen), /run and home, the checkout's helper in
# /usr/lib/karchy, and made-up programs over the ones that compile locales or
# reach the session:
#   locale       a locale is there when /run/t/compiled lists it; de_* and
#                fr_* write "," for a decimal; an LC_TIME twin with a
#                language's names when its folder is in /usr/lib/locale
#                (built by the real locale-time-names and localedef)
#   locale-gen   "compiles" every line that is on in /etc/locale.gen
#   pkexec       runs the helper as it is; /run/t/dismiss is a dismissed
#                password dialog
#   hyprctl      recorded: the session's environment
#   karchy's languages  English and a French of the test's own
#                (/usr/share/karchy/default/i18n/locales.json, which root's
#                helper reads and karchy-language is pointed at), since karchy
#                ships English only: the person's language is the real
#                karchy-language's, from ~/.config/karchy/language
#   karchy-notification-send  recorded
#   timedatectl, karchy-bar  answer what the status needs
# shellcheck disable=SC2016 # the quoted scripts are for the inner shells
set -u
root=$(cd "$(dirname "$0")/.." && pwd)
for needed in jq unshare; do
  command -v "$needed" >/dev/null || { echo "regional-format: $needed is needed"; exit 2; }
done
[[ -r /usr/share/i18n/SUPPORTED ]] || { echo "regional-format: glibc's /usr/share/i18n/SUPPORTED is needed"; exit 2; }

sandbox=$(mktemp -d)
trap 'chmod -R u+rwx "$sandbox" 2>/dev/null; rm -rf "$sandbox"' EXIT
mkdir -p "$sandbox"/{etc.up,etc.work,bin.up,bin.work,lib.up/karchy,lib.up/locale,lib.work,share.up/karchy/default/i18n,share.work,home,locales}
install -m755 "$root/system/datetime/locale-generate" "$sandbox/lib.up/karchy/locale-generate"
install -m755 "$root/system/datetime/locale-time-names" "$sandbox/lib.up/karchy/locale-time-names"
# karchy's languages, with a French beside the English it ships; "xx" is one
# root must not take (a word that isn't lower-case letters).
jq '. + {fr: {name: "Français", englishName: "French", formatLocale: "fr-FR", locale: "fr_FR.UTF-8",
  decimal: ",", zeroDigit: "0", namesModifier: "french"},
  xx: {name: "X", englishName: "X", formatLocale: "it-IT", locale: "it_IT.UTF-8", decimal: ",", zeroDigit: "0",
  namesModifier: "../x"}}' "$root/default/i18n/locales.json" >"$sandbox/share.up/karchy/default/i18n/locales.json"
# French installed, as its package would put it (D-343): its catalogs.
mkdir -p "$sandbox/share.up/karchy/default/i18n/fr"
for catalog in shell cli menu; do echo '{}' >"$sandbox/share.up/karchy/default/i18n/fr/$catalog.json"; done
install -m644 "$root/system/datetime/region-env.sh" "$sandbox/lib.up/karchy/region-env.sh"
printf '# made up\n#de_DE.UTF-8 UTF-8\n#de_DE ISO-8859-1\nen_US.UTF-8 UTF-8\n' >"$sandbox/etc.up/locale.gen"

stub() { cat >"$sandbox/bin.up/$1" && chmod 755 "$sandbox/bin.up/$1"; }
stub locale <<'STUB'
#!/bin/bash
name=${LC_ALL:-${LC_NUMERIC:-${LANG:-C}}}
there() { [[ $1 == C* || $1 == POSIX ]] || grep -qxF -- "$1" /run/t/compiled 2>/dev/null; }
case ${1:-} in
  -a) cat /run/t/compiled 2>/dev/null ;;
  '') time=${LC_TIME:-}
      if [[ $time == *.UTF-8@* && ! -f /usr/lib/locale/${time%%.*}.utf8@${time#*@}/LC_TIME ]]; then
        echo "locale: Cannot set LC_TIME to default locale" >&2
      fi
      # Any other variable naming a locale that isn't there is warned of too.
      for var in LC_CTYPE LC_NUMERIC LC_MONETARY LC_MEASUREMENT LC_PAPER; do
        [[ -z ${!var:-} ]] || there "${!var}" || echo "locale: Cannot set $var to default locale" >&2
      done ;;
  charmap) if there "$name"; then echo UTF-8; else echo "locale: Cannot set LC_ALL to default locale" >&2; echo ANSI_X3.4-1968; fi ;;
  decimal_point) if there "$name" && [[ $name == de_* || $name == fr_* ]]; then echo ,; else echo .; fi ;;
esac
STUB
stub locale-gen <<'STUB'
#!/bin/bash
echo "locale-gen" >>/run/t/log
sed -n 's/^\([^#][^ ]*\) UTF-8$/\1/p' /etc/locale.gen >>/run/t/compiled
STUB
stub pkexec <<'STUB'
#!/bin/bash
[[ -e /run/t/dismiss ]] && exit 126
echo "pkexec $*" >>/run/t/log
exec "$@"
STUB
stub hyprctl <<'STUB'
#!/bin/bash
echo "hyprctl $*" >>/run/t/log
STUB
stub timedatectl <<'STUB'
#!/bin/bash
[[ $1 == show ]] && echo Europe/Berlin
exit 0
STUB
stub karchy-bar <<'STUB'
#!/bin/bash
[[ $1 == position ]] && echo top
[[ $1 == get ]] && echo "dddd HH:mm"
exit 0
STUB

inside='
  sandbox=$1; shift
  mount -t overlay overlay -o "lowerdir=/etc,upperdir=$sandbox/etc.up,workdir=$sandbox/etc.work" /etc &&
    mount -t overlay overlay -o "lowerdir=/usr/bin,upperdir=$sandbox/bin.up,workdir=$sandbox/bin.work" /usr/bin &&
    mount -t overlay overlay -o "lowerdir=/usr/lib,upperdir=$sandbox/lib.up,workdir=$sandbox/lib.work" /usr/lib &&
    mount -t overlay overlay -o "lowerdir=/usr/share,upperdir=$sandbox/share.up,workdir=$sandbox/share.work" /usr/share &&
    mount -t tmpfs tmpfs /run || exit 90
  mkdir -p /run/t
  checkout=$1; shift
  unset HYPRLAND_INSTANCE_SIGNATURE LC_ALL LC_TIME LC_NUMERIC LC_MONETARY LC_MEASUREMENT LC_PAPER KARCHY_REGION
  export KARCHY_PATH=$checkout PATH=$checkout/bin:/usr/bin HOME=$sandbox/home XDG_CONFIG_HOME=$sandbox/home/.config \
    XDG_STATE_HOME=$sandbox/home/.local/state LANG=en_US.UTF-8 KARCHY_LOCALES_JSON=/usr/share/karchy/default/i18n/locales.json
  exec "$@"'
if ! unshare -rm bash -c "$inside" _ "$sandbox" "$root" true 2>/dev/null; then
  echo "skip regional-format (no user namespace with an overlay here)"
  # A check that didn't run must not pass where nobody reads the output.
  [[ -z ${CI:-} ]] || exit 1
  exit 0
fi

cat >"$sandbox/cases" <<'CASES'
set -u
t=/run/t
fails=0
ok() { echo "ok   $1"; }
bad() { echo "FAIL $1"; fails=1; }
# is <name> <got> <want>
is() { if [[ $2 == "$3" ]]; then ok "$1"; else bad "$1: got [$2], want [$3]"; fi; }
datetime() { karchy-settings-datetime "$@" 2>$t/err; }
region() { datetime status | jq -c '.region'; }
log() { [[ -e $t/log ]] && tr '\n' ';' <$t/log; }
clear_log() { rm -f $t/log; }
conf=$XDG_CONFIG_HOME/karchy/region.conf
keys() { [[ -e $conf ]] && grep -v '^#' "$conf" | tr '\n' ' '; }
echo en_US.UTF-8 >$t/compiled

# ---- the list
formats=$(datetime formats)
is "every UTF-8 locale but C, once" "$(wc -l <<<"$formats")" "$(grep -c ' UTF-8$' /usr/share/i18n/SUPPORTED | awk '{print $1 - 1}')"
is "names unique" "$(cut -f2 <<<"$formats" | sort | uniq -d)" ""
for row in "en_GB.UTF-8	English (United Kingdom)" "en_US.UTF-8	English (United States)" \
  "de_CH.UTF-8	German (Switzerland)" "pt_BR.UTF-8	Portuguese (Brazil)" "fr_CA.UTF-8	French (Canada)" \
  "sr_RS@latin	Serbian (Serbia, Latin)" "ca_ES@valencia	Catalan (Spain, Valencian)" "eo	Esperanto" \
  "nds_DE	Low German (Germany)"; do
  grep -qxF -- "$row" <<<"$formats" && ok "lists ${row%%	*} as ${row#*	}" || bad "lists [$row]"
done
is "sorted by name" "$(cut -f2 <<<"$formats" | sort -f -c 2>&1 && echo sorted)" "sorted"

# ---- nothing chosen
is "the defaults: no file" "$([[ -e $conf ]] && echo file)" ""
is "status: the language's format" "$(region)" '{"format":"","languageFormat":"en_US.UTF-8","firstDay":""}'

# ---- a format this computer has
echo en_GB.UTF-8 >>$t/compiled
is "a format that is there" "$(datetime format en_GB | jq -c '.region.format')" '"en_GB.UTF-8"'
is "...asks nothing of root" "$(log)" ""
is "...is the person's" "$(keys)" "format=en_GB.UTF-8 "
head -n 1 "$conf" | grep -q '^# Settings › Language & region' && ok "the file says what writes it" || bad "the file's first line"

# ---- the first day
datetime first-day thursday >/dev/null
is "first day" "$(region)" '{"format":"en_GB.UTF-8","languageFormat":"en_US.UTF-8","firstDay":"thursday"}'
datetime first-day thursday >/dev/null
is "...again changes nothing" "$(keys)" "format=en_GB.UTF-8 firstDay=thursday "
datetime first-day friday >/dev/null
is "...another" "$(keys)" "format=en_GB.UTF-8 firstDay=friday "
datetime first-day funday && bad "a day that isn't" || is "a day that isn't is refused" "$(cat $t/err)" '"funday" is not a day. One of: sunday monday tuesday wednesday thursday friday saturday'
datetime first-day Monday >/dev/null && bad "days are lower case"
is "...and changes nothing" "$(keys)" "format=en_GB.UTF-8 firstDay=friday "
datetime first-day default >/dev/null
is "default: the format's own" "$(keys)" "format=en_GB.UTF-8 "
datetime first-day monday >/dev/null

# ---- a format to add
clear_log
datetime format de_DE.UTF-8 >/dev/null
is "a format to add: the helper through pkexec, with the language" "$(log)" "pkexec /usr/lib/karchy/locale-generate de_DE.UTF-8 en_US.UTF-8;locale-gen;"
is "...turned on in locale.gen, in place" "$(grep -n 'de_DE' /etc/locale.gen | tr '\n' ' ')" "2:de_DE.UTF-8 UTF-8 3:#de_DE ISO-8859-1 "
is "...the format, and the first day goes with the old one" "$(keys)" "format=de_DE.UTF-8 "
is "...and its twin with the language's names, LC_TIME alone" "$(ls /usr/lib/locale/de_DE.utf8@english | tr '\n' ' ')" "karchy-source LC_TIME "
is "...whose months are English, the language's" "$(LOCPATH=/usr/lib/locale LANG=C LC_TIME=de_DE.UTF-8@english date -d 2026-12-03 '+%A, %x, %B' 2>&1)" "Thursday, 03.12.2026, December"
clear_log
datetime format de_DE.UTF-8 >/dev/null
is "the same again asks nothing" "$(log)" ""

clear_log
touch $t/dismiss
datetime format fr_FR.UTF-8 && bad "a dismissed dialog" || is "a dismissed dialog says so" "$(cat $t/err)" "Canceled."
rm $t/dismiss
is "...and keeps the format" "$(keys)" "format=de_DE.UTF-8 "
datetime format xx_YY && bad "a format glibc hasn't" || is "a format glibc hasn't is refused" "$(cat $t/err)" '"xx_YY" is not a regional format. See: karchy-settings-datetime formats'
datetime format '../../etc/passwd' && bad "a path"
datetime format 'de_DE.UTF-8 UTF-8' && bad "a line of SUPPORTED"
is "...and keep the format" "$(keys)" "format=de_DE.UTF-8 "

# ---- a format whose twin can't be built: kept, dates in the format itself,
# and not asked for again until glibc changes
cp /usr/lib/karchy/locale-time-names $t/time-names
printf '#!/bin/bash\n[[ $1 == --twin ]] && exec %s "$@"\nexit 1\n' $t/time-names >/usr/lib/karchy/locale-time-names
clear_log
datetime format it_IT.UTF-8 >/dev/null
is "a twin that fails: the format is still saved" "$(keys)" "format=it_IT.UTF-8 "
is "...after one try" "$(log)" "pkexec /usr/lib/karchy/locale-generate it_IT.UTF-8 en_US.UTF-8;locale-gen;"
datetime format de_DE.UTF-8 >/dev/null
clear_log
datetime format it_IT.UTF-8 >/dev/null
is "...picked again, nothing is asked" "$(log)" ""
is "...and it is the format" "$(keys)" "format=it_IT.UTF-8 "
cp $t/time-names /usr/lib/karchy/locale-time-names
datetime format de_DE.UTF-8 >/dev/null

# ---- the twin seen through a session with another variable naming a locale
# that isn't there
datetime format en_GB.UTF-8 >/dev/null
clear_log
(HYPRLAND_INSTANCE_SIGNATURE=x LC_CTYPE=xx_XX.UTF-8 datetime format de_DE.UTF-8 >/dev/null) 2>/dev/null
is "the session's dates take the twin whatever else is set" "$(log | grep -o 'hl.env("LC_TIME", "[^"]*"')" 'hl.env("LC_TIME", "de_DE.UTF-8@english"'

# ---- the session: apps opened from now on, through Hyprland
clear_log
HYPRLAND_INSTANCE_SIGNATURE=x datetime format en_GB.UTF-8 >/dev/null
is "the session's apps" "$(log)" 'hyprctl eval hl.env("LC_TIME", "en_GB.UTF-8", true);hyprctl eval hl.env("LC_NUMERIC", "en_GB.UTF-8", true);hyprctl eval hl.env("LC_MONETARY", "en_GB.UTF-8", true);hyprctl eval hl.env("LC_MEASUREMENT", "en_GB.UTF-8", true);hyprctl eval hl.env("LC_PAPER", "en_GB.UTF-8", true);'
clear_log
HYPRLAND_INSTANCE_SIGNATURE=x datetime format default >/dev/null
is "default: the language's format again" "$(log | grep -o 'hl.env("LC_TIME", "[^"]*"')" 'hl.env("LC_TIME", "en_US.UTF-8"'
is "...and no file" "$([[ -e $conf ]] && echo file)" ""
datetime format de_DE >/dev/null
datetime format en_US.UTF-8 >/dev/null
is "the language's own format is no choice" "$([[ -e $conf ]] && echo file)" ""

# ---- the root helper itself
helper=/usr/lib/karchy/locale-generate
en=en_US.UTF-8
clear_log
$helper fr_FR.UTF-8 $en
is "a format not in locale.gen is added at its end" "$(tail -n 1 /etc/locale.gen)" "fr_FR.UTF-8 UTF-8"
is "...and compiled" "$(log)" "locale-gen;"
clear_log
$helper fr_FR.UTF-8 $en
is "one already there: nothing" "$(log)" ""
is "...and no second line" "$(grep -c '^fr_FR.UTF-8 UTF-8$' /etc/locale.gen)" "1"
$helper sr_RS@latin $en && is "a modifier" "$(grep -c '^sr_RS@latin UTF-8$' /etc/locale.gen)" "1" || bad "a modifier: $?"
is "...whose twin keeps its modifier" "$(cat /usr/lib/locale/sr_RS.utf8@english-latin/karchy-source)" "sr_RS@latin"
$helper sr_RS $en >/dev/null
is "...apart from the Cyrillic format's" "$(cat /usr/lib/locale/sr_RS.utf8@english/karchy-source) $(cat /usr/lib/locale/sr_RS.utf8@english-latin/karchy-source)" "sr_RS sr_RS@latin"
is "...which writes its own dates" "$(LOCPATH=/usr/lib/locale LANG=C LC_TIME=sr_RS.UTF-8@english-latin date -d 2026-12-03 '+%A %B')" "Thursday December"
$helper en_GB.UTF-8 $en >/dev/null
is "an English format has no twin with English" "$([[ -e /usr/lib/locale/en_GB.utf8@english ]] && echo twin)" ""
rm -rf /usr/lib/locale/fr_FR.utf8@english
clear_log
$helper fr_FR.UTF-8 $en
is "a format there without its twin: the twin is built, nothing compiled" "$(log)$(ls /usr/lib/locale/fr_FR.utf8@english)" "karchy-source
LC_TIME"
: >/usr/lib/locale/fr_FR.utf8@english/LC_TIME
/usr/lib/karchy/locale-time-names --refresh
is "refresh (after a glibc update): every twin built again" "$(LOCPATH=/usr/lib/locale LANG=C LC_TIME=fr_FR.UTF-8@english date -d 2026-12-03 '+%x %B')" "03/12/2026 December"
mkdir /usr/lib/locale/xx_YY.utf8@english && echo "xx_YY.UTF-8" >/usr/lib/locale/xx_YY.utf8@english/karchy-source
/usr/lib/karchy/locale-time-names --refresh
is "...and one whose format glibc no longer has goes" "$([[ -e /usr/lib/locale/xx_YY.utf8@english ]] && echo there)" ""
mkdir /usr/lib/locale/de_DE.utf8@klingon && echo "de_DE.UTF-8" >/usr/lib/locale/de_DE.utf8@klingon/karchy-source
/usr/lib/karchy/locale-time-names --refresh
is "...and one whose language karchy no longer has" "$([[ -e /usr/lib/locale/de_DE.utf8@klingon ]] && echo there)" ""
# A locale someone compiled by hand beside the archive, with a modifier: no
# mark of karchy's, so not a twin, whatever its name.
mkdir /usr/lib/locale/sr_RS.utf8@latin && : >/usr/lib/locale/sr_RS.utf8@latin/LC_TIME
/usr/lib/karchy/locale-time-names --refresh
is "...and a folder without karchy's mark stays" "$(ls /usr/lib/locale/sr_RS.utf8@latin)" "LC_TIME"
rm -rf /usr/lib/locale/sr_RS.utf8@latin
# A twin an earlier build shared between sr_RS and sr_RS@latin: the Cyrillic
# format's again, and the Latin one gets its own.
rm -rf /usr/lib/locale/sr_RS.utf8@english-latin
echo sr_RS@latin >/usr/lib/locale/sr_RS.utf8@english/karchy-source
/usr/lib/karchy/locale-time-names --refresh
is "...and a shared twin is split" "$(cat /usr/lib/locale/sr_RS.utf8@english/karchy-source) $(cat /usr/lib/locale/sr_RS.utf8@english-latin/karchy-source)" "sr_RS sr_RS@latin"
is "--twin: the folder" "$(/usr/lib/karchy/locale-time-names --twin de_DE.UTF-8 fr_FR.UTF-8)" "/usr/lib/locale/de_DE.utf8@french"
is "--twin: none for a format in the language" "$(/usr/lib/karchy/locale-time-names --twin fr_CA.UTF-8 fr_FR.UTF-8; echo $?)" "
0"
is "--twin builds nothing" "$([[ -e /usr/lib/locale/de_DE.utf8@french ]] && echo built)" ""
names() { /usr/lib/karchy/locale-time-names "$@" 2>/dev/null; echo $?; }
for arg in xx_YY '../etc' 'de_DE.UTF-8 UTF-8' '' '--help'; do
  is "locale-time-names refuses the format [$arg]" "$(names "$arg" $en)" "64"
done
# The language: SUPPORTED and one of karchy's, as locales.json writes it
# (Dutch and Italian are languages karchy has no package for).
for arg in xx_YY.UTF-8 nl_NL.UTF-8 en_US en_GB.UTF-8 it_IT.UTF-8 '../etc' "$en x" '' '--refresh'; do
  is "locale-time-names refuses the language [$arg]" "$(names de_DE.UTF-8 "$arg")" "64"
  is "...--twin too" "$(names --twin de_DE.UTF-8 "$arg")" "64"
done
is "locale-time-names refuses one name" "$(names de_DE.UTF-8)" "64"
is "...and three" "$(names de_DE.UTF-8 $en $en)" "64"
is "...and an option first" "$(names --refresh de_DE.UTF-8)" "64"
for arg in xx_YY de_DE '../etc' 'de_DE.UTF-8 UTF-8' '' '-h'; do
  $helper "$arg" $en 2>/dev/null; code=$?
  is "the helper refuses [$arg]" "$code" "64"
done
clear_log
for arg in xx_YY.UTF-8 nl_NL.UTF-8 it_IT.UTF-8 '../etc' '' '-h'; do
  $helper de_AT.UTF-8 "$arg" 2>/dev/null; code=$?
  is "the helper refuses the language [$arg]" "$code" "64"
done
is "...before it changes anything" "$(log)$(grep -c '^de_AT' /etc/locale.gen)" "0"
$helper de_DE.UTF-8 2>/dev/null; is "...and one argument" "$?" "64"
$helper de_DE.UTF-8 $en extra 2>/dev/null; is "...and three" "$?" "64"
is "locale.gen keeps its comments" "$(head -n 1 /etc/locale.gen)" "# made up"

# ---- the computer's migration: twins for the formats picked before
rm -rf /usr/lib/locale/*@english
printf 'de_AT.UTF-8 UTF-8\n' >>/etc/locale.gen
bash -euo pipefail "$(ls "$KARCHY_PATH"/migrations/machine/*-locale-english-names.sh)"
is "machine migration: a twin for each format that is on, none for English" "$(ls /usr/lib/locale | grep '@english' | tr '\n' ' ')" \
  "de_AT.utf8@english de_DE.utf8@english fr_FR.utf8@english it_IT.utf8@english sr_RS.utf8@english sr_RS.utf8@english-latin "
sed -i '/^de_AT.UTF-8 UTF-8$/d' /etc/locale.gen

# ---- the session's environment at sign-in
region_env() { region_env_with; }
# As uwsm's env and profile.d source it: KARCHY_PATH set, karchy's commands
# on PATH.
session_env=(HOME="$HOME" XDG_CONFIG_HOME="$XDG_CONFIG_HOME" KARCHY_PATH="$KARCHY_PATH" KARCHY_LOCALES_JSON="$KARCHY_LOCALES_JSON"
  PATH="$KARCHY_PATH/bin:/usr/bin")
region_env_with() { env -i "${session_env[@]}" "$@" sh -c '. /usr/lib/karchy/region-env.sh; echo "${LC_TIME:-none} ${LC_NUMERIC:-none} ${LC_MONETARY:-none} ${LC_MEASUREMENT:-none} ${LC_PAPER:-none} ${karchy_region:-clean}"' 2>/dev/null; }
is "no format: nothing set" "$(region_env)" "none none none none none clean"
datetime format de_DE.UTF-8 >/dev/null
is "a format: the five, dates with the language's (English) names" "$(region_env)" "de_DE.UTF-8@english de_DE.UTF-8 de_DE.UTF-8 de_DE.UTF-8 de_DE.UTF-8 clean"
is "...also with another variable naming a locale that isn't there" "$(region_env_with LC_CTYPE=xx_XX.UTF-8)" "de_DE.UTF-8@english de_DE.UTF-8 de_DE.UTF-8 de_DE.UTF-8 de_DE.UTF-8 clean"
mv /usr/lib/locale/de_DE.utf8@english /run/t/twin
is "...without its twin, dates in the format itself" "$(region_env)" "de_DE.UTF-8 de_DE.UTF-8 de_DE.UTF-8 de_DE.UTF-8 de_DE.UTF-8 clean"
mv /run/t/twin /usr/lib/locale/de_DE.utf8@english
sed -i '/^de_DE.UTF-8$/d' $t/compiled
is "a format no longer there: nothing set" "$(region_env)" "none none none none none clean"
echo de_DE.UTF-8 >>$t/compiled
# Back to the default in a running session: the shell's apps start from a
# login shell that still has what was set at sign-in.
rm -f "$conf"
inherited() { env -i "${session_env[@]}" "$@" sh -c '. /usr/lib/karchy/region-env.sh; echo "${LC_TIME:-none} ${LC_PAPER:-none} ${KARCHY_REGION:-none}"' 2>/dev/null; }
is "default again: what it set is undone" "$(inherited LC_TIME=de_DE.UTF-8 LC_PAPER=de_DE.UTF-8 KARCHY_REGION=de_DE.UTF-8)" "none none none"
is "...the twin too" "$(inherited LC_TIME=de_DE.UTF-8@english LC_PAPER=de_DE.UTF-8 KARCHY_REGION=de_DE.UTF-8)" "none none none"
is "...but not the person's own" "$(inherited LC_TIME=en_DK.UTF-8 LC_PAPER=de_DE.UTF-8 KARCHY_REGION=de_DE.UTF-8)" "en_DK.UTF-8 none none"
is "...nor without a mark of its own" "$(inherited LC_TIME=de_DE.UTF-8)" "de_DE.UTF-8 none none"
printf 'format=en_GB.UTF-8\n' >"$conf"
is "another format replaces the old" "$(inherited LC_TIME=de_DE.UTF-8 KARCHY_REGION=de_DE.UTF-8)" "en_GB.UTF-8 en_GB.UTF-8 en_GB.UTF-8"
printf 'format=$(touch /run/t/ran)\n' >"$conf"
region_env >/dev/null
is "the file is read, never run" "$([[ -e $t/ran ]] && echo ran)" ""

# ---- month and day names follow the language (D-339); the format a person
# chose doesn't. karchy ships English only, so the language here is the
# test's French (karchy-language reads its table from KARCHY_LOCALES_JSON).
lang_file=$XDG_CONFIG_HOME/karchy/language
english() { rm -f "$lang_file"; }
french() { mkdir -p "${lang_file%/*}" && echo fr >"$lang_file"; }
when() { LOCPATH=/usr/lib/locale LANG=C LC_TIME=$1 date -d '2026-12-03 15:00' "${2:-+%A, %x, %B}" 2>&1; }
english
rm -f "$conf"
datetime format de_DE.UTF-8 >/dev/null
datetime first-day sunday >/dev/null
french
is "karchy-language: French's names" "$(karchy-language names)" "french"
is "...English's" "$(karchy-language names en)" "english"
# The formats' names in the display language: CLDR's, from ICU, where ICU
# has the name; the English one stays beside it for the search.
if compgen -G "/usr/lib/libicuuc.so.[0-9]*" >/dev/null; then
  french_formats=$(datetime formats)
  is "formats in French: the same formats" "$(cut -f1 <<<"$french_formats" | sort)" "$(cut -f1 <<<"$formats" | sort)"
  for row in "en_GB.UTF-8	English (United Kingdom)	Anglais (Royaume-Uni)" \
    "de_CH.UTF-8	German (Switzerland)	Allemand (Suisse)" \
    "sr_RS@latin	Serbian (Serbia, Latin)	Serbe (latin, Serbie)" \
    "tt_RU@iqtelif	Tatar (Russia, IQTElif)"; do
    grep -qxF -- "$row" <<<"$french_formats" && ok "...${row%%	*} as [${row#*	}]" || bad "...lists [$row]: $(grep -F -- "${row%%	*}	" <<<"$french_formats")"
  done
  is "...in French order" "$(grep -E '^(de_DE|el_GR|en_GB)\.' <<<"$french_formats" | cut -f3 | tr '\n' '|')" \
    "Allemand (Allemagne)|Anglais (Royaume-Uni)|Grec (Grèce)|"
else
  ok "formats in French: no ICU here, the names stay English"
fi
clear_log
HYPRLAND_INSTANCE_SIGNATURE=x datetime apply >/dev/null
is "a language change: the saved format's twin with the new names, through pkexec" "$(log | grep -o 'pkexec [^;]*')" \
  "pkexec /usr/lib/karchy/locale-generate de_DE.UTF-8 fr_FR.UTF-8"
is "...in the format's order with French names" "$(when de_DE.UTF-8@french)" "jeudi, 03.12.2026, décembre"
is "...for apps opened from now on" "$(log | grep -o 'hl.env("LC_[A-Z]*", "[^"]*"' | tr '\n' ' ')" \
  'hl.env("LC_TIME", "de_DE.UTF-8@french" hl.env("LC_NUMERIC", "de_DE.UTF-8" hl.env("LC_MONETARY", "de_DE.UTF-8" hl.env("LC_MEASUREMENT", "de_DE.UTF-8" hl.env("LC_PAPER", "de_DE.UTF-8" '
is "...the format the person chose is kept, first day and all" "$(keys)" "format=de_DE.UTF-8 firstDay=sunday "
is "...the English twin stays for others on the computer" "$(when de_DE.UTF-8@english)" "Thursday, 03.12.2026, December"
is "...and the next sign-in takes it" "$(region_env)" "de_DE.UTF-8@french de_DE.UTF-8 de_DE.UTF-8 de_DE.UTF-8 de_DE.UTF-8 clean"
is "the status: French's format is the language's" "$(region)" '{"format":"de_DE.UTF-8","languageFormat":"fr_FR.UTF-8","firstDay":"sunday"}'
clear_log
datetime apply >/dev/null
is "again: nothing asked of root" "$(log)" ""
rm -rf /usr/lib/locale/de_DE.utf8@french
touch $t/dismiss
clear_log
HYPRLAND_INSTANCE_SIGNATURE=x datetime apply >/dev/null 2>&1
rm $t/dismiss
is "a dismissed dialog: apps still take the format, with its own names" "$(log | grep -o 'hl.env("LC_TIME", "[^"]*"')" 'hl.env("LC_TIME", "de_DE.UTF-8"'
datetime apply >/dev/null
is "...and the next apply builds the twin" "$(when de_DE.UTF-8@french '+%B')" "décembre"
# A format whose language is the person's has those names already.
echo fr_CA.UTF-8 >>$t/compiled
clear_log
HYPRLAND_INSTANCE_SIGNATURE=x datetime format fr_CA.UTF-8 >/dev/null
is "a format in the language: no twin, nothing asked" "$(log | grep -o 'pkexec\|hl.env("LC_TIME", "[^"]*"')" 'hl.env("LC_TIME", "fr_CA.UTF-8"'
is "...the format itself at sign-in" "$(region_env)" "fr_CA.UTF-8 fr_CA.UTF-8 fr_CA.UTF-8 fr_CA.UTF-8 fr_CA.UTF-8 clean"
# English formats with French names.
datetime format en_GB.UTF-8 >/dev/null
is "an English format with French: its twin" "$(when en_GB.UTF-8@french '+%A %d %B %Y, %p')" "jeudi 03 décembre 2026, pm"
is "...at sign-in" "$(region_env | cut -d' ' -f1)" "en_GB.UTF-8@french"
datetime format en_US.UTF-8 >/dev/null
is "...12 hours: French has no AM and PM, so the format keeps its own" "$(when en_US.UTF-8@french '+%A, %I %p, %B')" "jeudi, 03 PM, décembre"
datetime format sr_RS@latin >/dev/null
is "a format with a modifier: its own twin with French names" "$(cat /usr/lib/locale/sr_RS.utf8@french-latin/karchy-source) $(when sr_RS.UTF-8@french-latin '+%A %B')" "sr_RS@latin jeudi décembre"
# Back to English: what the person chose stays, the names follow.
datetime format en_GB.UTF-8 >/dev/null
english
clear_log
datetime apply >/dev/null
is "back to English: the saved format stays" "$(keys)" "format=en_GB.UTF-8 "
is "...an English format has no twin" "$(region_env | cut -d' ' -f1)" "en_GB.UTF-8"
is "...nothing asked of root" "$(log)" ""
# Unsaved: the format follows the language.
datetime format default >/dev/null
is "no format chosen: nothing saved" "$([[ -e $conf ]] && echo file)" ""
french
is "...the status follows the language" "$(region)" '{"format":"","languageFormat":"fr_FR.UTF-8","firstDay":""}'
clear_log
HYPRLAND_INSTANCE_SIGNATURE=x datetime apply >/dev/null
is "...apps opened from now on take the new language's format" "$(log | grep -o 'hl.env("LC_[A-Z]*", "[^"]*"' | tr '\n' ' ')" \
  'hl.env("LC_TIME", "fr_FR.UTF-8" hl.env("LC_NUMERIC", "fr_FR.UTF-8" hl.env("LC_MONETARY", "fr_FR.UTF-8" hl.env("LC_MEASUREMENT", "fr_FR.UTF-8" hl.env("LC_PAPER", "fr_FR.UTF-8" '
is "...and still nothing is saved" "$([[ -e $conf ]] && echo file)" ""
is "...the sign-in leaves them to the language" "$(region_env)" "none none none none none clean"
# French's own format is no choice in French; a saved one stays a choice.
datetime format fr_FR.UTF-8 >/dev/null
is "the language's own format is no choice in French either" "$([[ -e $conf ]] && echo file)" ""
datetime format de_DE.UTF-8 >/dev/null
english
datetime apply >/dev/null
is "German saved in French, then English: still German" "$(keys) $(region_env | cut -d' ' -f1)" "format=de_DE.UTF-8  de_DE.UTF-8@english"
# Back to the default in a session whose twin was French's.
french
rm -f "$conf"
is "default again: a French twin set before is undone" "$(inherited LC_TIME=de_DE.UTF-8@french LC_PAPER=de_DE.UTF-8 KARCHY_REGION=de_DE.UTF-8)" "none none none"
# A twin that can't be built for one language is tried for another.
mkdir -p "${XDG_STATE_HOME}/karchy"
printf 'it_IT.UTF-8@french\t%s\n' "$(getconf GNU_LIBC_VERSION)" >"$XDG_STATE_HOME/karchy/time-names-failed"
echo it_IT.UTF-8 >>$t/compiled
clear_log
datetime format it_IT.UTF-8 >/dev/null
is "a twin that failed in French isn't asked for again" "$(log)" ""
english
rm -rf /usr/lib/locale/it_IT.utf8@english
clear_log
datetime format default >/dev/null
datetime format it_IT.UTF-8 >/dev/null
is "...but English's is" "$(log | grep -o 'pkexec [^;]*')" "pkexec /usr/lib/karchy/locale-generate it_IT.UTF-8 en_US.UTF-8"
datetime format default >/dev/null

# ---- the language command itself: a change sets the names, never the format
datetime format de_DE.UTF-8 >/dev/null
mkdir -p $t/first
printf '#!/bin/bash\necho "notification $*" >>/run/t/log\n' >$t/first/karchy-notification-send
chmod 755 $t/first/karchy-notification-send
echo fr_FR.UTF-8 >>$t/compiled
rm -rf /usr/lib/locale/de_DE.utf8@french
clear_log
PATH=$t/first:$PATH karchy-language fr >/dev/null 2>$t/err
is "karchy-language fr: the language" "$(cat "$lang_file")" "fr"
is "...builds the format's twin with French names" "$(log | grep -o 'pkexec [^;]*')" "pkexec /usr/lib/karchy/locale-generate de_DE.UTF-8 fr_FR.UTF-8"
is "...keeps the format" "$(keys)" "format=de_DE.UTF-8 "
is "...the next sign-in has French names" "$(region_env | cut -d' ' -f1)" "de_DE.UTF-8@french"
PATH=$t/first:$PATH karchy-language en >/dev/null 2>$t/err
is "karchy-language en: the format still" "$(keys) $(region_env | cut -d' ' -f1)" "format=de_DE.UTF-8  de_DE.UTF-8@english"
english
datetime format default >/dev/null

# ---- sizes follow the decimal sign
echo de_DE.UTF-8 >>$t/compiled
is "a size in German" "$(LC_NUMERIC=de_DE.UTF-8 karchy-format-size 25460000000)" "25,5 GB"
is "a size in English" "$(LC_NUMERIC=en_GB.UTF-8 karchy-format-size 25460000000)" "25.5 GB"

# ---- the status in a session whose decimal sign is a comma: the clock's
# last sync is still a number (stat writes its fraction in LC_NUMERIC's sign;
# LC_ALL, since glibc takes none of a locale when one part of it is missing)
mkdir -p /run/systemd/timesync && touch -d @1796346699.25 /run/systemd/timesync/synchronized
if [[ -n ${GERMAN_LOCPATH:-} ]]; then
  is "status in German: the last sync" "$(LOCPATH=$GERMAN_LOCPATH LC_ALL=de_DE.UTF-8 datetime status | jq -c '.lastSync')" "1796346699"
else
  echo "skip: the status in German (localedef couldn't compile de_DE)"
fi

exit $fails
CASES

# A German locale of the test's own, for the status's numbers (localedef into
# a folder read through LOCPATH, as tests/format.sh does).
if localedef -i de_DE -f UTF-8 "$sandbox/locales/de_DE.UTF-8" 2>/dev/null; then
  export GERMAN_LOCPATH=$sandbox/locales
elif [[ -n ${CI:-} ]]; then
  echo "FAIL: localedef couldn't compile de_DE"
  exit 1
fi

out=$(unshare -rm bash -c "$inside" _ "$sandbox" "$root" bash "$sandbox/cases" 2>&1)
status=$?
echo "$out"

# ---- the person's migration: the calendar's own first day moves
migration=$root/migrations/user/1796343298-calendar-first-day.sh
home=$sandbox/migration-home
mkdir -p "$home/.config/karchy"
shell=$home/.config/karchy/shell.json
conf=$home/.config/karchy/region.conf
migrate() { env -u HYPRLAND_INSTANCE_SIGNATURE HOME="$home" XDG_CONFIG_HOME="$home/.config" bash "$migration"; }
check() {
  if [[ $2 == "$3" ]]; then echo "ok   $1"; else echo "FAIL $1: got [$2], want [$3]"; status=1; fi
}
while read -r value want; do
  rm -f "$conf"
  printf '{"bar":{"position":"top","layout":{"left":[{"id":"karchy.menu"}],"center":[{"id":"karchy.clock","format":"dddd HH:mm","weekStartDay":%s}]}},"other":1}\n' "$value" >"$shell"
  migrate
  check "migration: $value" "$(sed -n 's/^firstDay=//p' "$conf" 2>/dev/null)" "$want"
  check "migration: $value leaves shell.json" "$(jq -c '[.bar.layout.center[0], .other]' "$shell")" '[{"id":"karchy.clock","format":"dddd HH:mm"},1]'
done <<'VALUES'
"monday" monday
"Mon" monday
0 sunday
6 saturday
"3" wednesday
"nonsense"
VALUES
printf 'format=en_GB.UTF-8\nfirstDay=friday\n' >"$conf"
printf '{"bar":{"layout":{"center":[{"id":"karchy.clock","weekStartDay":"monday"}]}}}\n' >"$shell"
migrate
check "migration: a first day set already stays" "$(grep -v '^#' "$conf" | tr '\n' ' ')" "format=en_GB.UTF-8 firstDay=friday "
printf 'format=en_GB.UTF-8' >"$conf"
printf '{"bar":{"layout":{"center":[{"id":"karchy.clock","weekStartDay":"monday"}]}}}\n' >"$shell"
migrate
check "migration: a last line without its newline keeps its line" "$(grep -v '^#' "$conf" | tr '\n' ' ')" "format=en_GB.UTF-8 firstDay=monday "
cp "$conf" "$sandbox/conf-before"
migrate
check "migration: again leaves region.conf" "$(cmp -s "$conf" "$sandbox/conf-before" && echo same)" "same"
cp "$shell" "$sandbox/before"
migrate
check "migration: again changes nothing" "$(cmp -s "$shell" "$sandbox/before" && echo same)" "same"
printf 'not json\n' >"$shell"
migrate
check "migration: a shell.json it can't read is left as it is" "$?:$(cat "$shell")" "0:not json"
rm -f "$shell"
migrate
check "migration: no shell.json" "$?" "0"

(( status == 0 )) && echo "regional-format: all as expected"
exit "$status"
