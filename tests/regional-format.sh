#!/bin/bash
# Each person's regional format and first day of the week (D-287, D-288):
# karchy-settings-datetime's formats, format and first-day, the root helper
# system/datetime/locale-generate that adds a format to the computer, the
# session's environment (system/datetime/region-env.sh), and the person's
# migration that moves the calendar's old first day.
# Usage: tests/regional-format.sh
#
# Runs as an ordinary user and changes nothing on the machine: everything
# happens in a user namespace where this user plays root, with a made-up
# /etc (its own locale.gen), /run and home, the checkout's helper in
# /usr/lib/karchy, and made-up programs over the ones that compile locales or
# reach the session:
#   locale       a locale is there when /run/t/compiled lists it; de_* and
#                fr_* write "," for a decimal; an LC_TIME twin with English
#                names when its folder is in /usr/lib/locale (built by the
#                real locale-english-names and localedef)
#   locale-gen   "compiles" every line that is on in /etc/locale.gen
#   pkexec       runs the helper as it is; /run/t/dismiss is a dismissed
#                password dialog
#   hyprctl      recorded: the session's environment
#   karchy-language  the language's format, en_US.UTF-8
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
mkdir -p "$sandbox"/{etc.up,etc.work,bin.up,bin.work,lib.up/karchy,lib.up/locale,lib.work,home,locales}
install -m755 "$root/system/datetime/locale-generate" "$sandbox/lib.up/karchy/locale-generate"
install -m755 "$root/system/datetime/locale-english-names" "$sandbox/lib.up/karchy/locale-english-names"
install -m644 "$root/system/datetime/region-env.sh" "$sandbox/lib.up/karchy/region-env.sh"
printf '# made up\n#de_DE.UTF-8 UTF-8\n#de_DE ISO-8859-1\nen_US.UTF-8 UTF-8\n' >"$sandbox/etc.up/locale.gen"

stub() { cat >"$sandbox/bin.up/$1" && chmod 755 "$sandbox/bin.up/$1"; }
stub locale <<'STUB'
#!/bin/bash
name=${LC_ALL:-${LC_NUMERIC:-${LANG:-C}}}
there() { [[ $1 == C* || $1 == POSIX ]] || grep -qxF -- "$1" /run/t/compiled 2>/dev/null; }
case ${1:-} in
  '') time=${LC_TIME:-}
      if [[ $time == *@english* && ! -f /usr/lib/locale/${time%%.*}.utf8@${time#*@}/LC_TIME ]]; then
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
stub karchy-language <<'STUB'
#!/bin/bash
[[ $1 == locale ]] && echo en_US.UTF-8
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
    mount -t tmpfs tmpfs /run || exit 90
  mkdir -p /run/t
  checkout=$1; shift
  unset HYPRLAND_INSTANCE_SIGNATURE LC_ALL LC_TIME LC_NUMERIC LC_MONETARY LC_MEASUREMENT LC_PAPER
  export KARCHY_PATH=$checkout PATH=$checkout/bin:/usr/bin HOME=$sandbox/home XDG_CONFIG_HOME=$sandbox/home/.config LANG=en_US.UTF-8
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
head -n 1 "$conf" | grep -q '^# Settings › Date & time' && ok "the file says what writes it" || bad "the file's first line"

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
is "a format to add: the helper through pkexec" "$(log)" "pkexec /usr/lib/karchy/locale-generate de_DE.UTF-8;locale-gen;"
is "...turned on in locale.gen, in place" "$(grep -n 'de_DE' /etc/locale.gen | tr '\n' ' ')" "2:de_DE.UTF-8 UTF-8 3:#de_DE ISO-8859-1 "
is "...the format, and the first day goes with the old one" "$(keys)" "format=de_DE.UTF-8 "
is "...and its twin with English names, LC_TIME alone" "$(ls /usr/lib/locale/de_DE.utf8@english | tr '\n' ' ')" "karchy-source LC_TIME "
is "...whose months are English" "$(LOCPATH=/usr/lib/locale LANG=C LC_TIME=de_DE.UTF-8@english date -d 2026-12-03 '+%A, %x, %B' 2>&1)" "Thursday, 03.12.2026, December"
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
cp /usr/lib/karchy/locale-english-names $t/english-names
printf '#!/bin/bash\nexit 1\n' >/usr/lib/karchy/locale-english-names
clear_log
datetime format it_IT.UTF-8 >/dev/null
is "a twin that fails: the format is still saved" "$(keys)" "format=it_IT.UTF-8 "
is "...after one try" "$(log)" "pkexec /usr/lib/karchy/locale-generate it_IT.UTF-8;locale-gen;"
datetime format de_DE.UTF-8 >/dev/null
clear_log
datetime format it_IT.UTF-8 >/dev/null
is "...picked again, nothing is asked" "$(log)" ""
is "...and it is the format" "$(keys)" "format=it_IT.UTF-8 "
cp $t/english-names /usr/lib/karchy/locale-english-names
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
clear_log
$helper fr_FR.UTF-8
is "a format not in locale.gen is added at its end" "$(tail -n 1 /etc/locale.gen)" "fr_FR.UTF-8 UTF-8"
is "...and compiled" "$(log)" "locale-gen;"
clear_log
$helper fr_FR.UTF-8
is "one already there: nothing" "$(log)" ""
is "...and no second line" "$(grep -c '^fr_FR.UTF-8 UTF-8$' /etc/locale.gen)" "1"
$helper sr_RS@latin && is "a modifier" "$(grep -c '^sr_RS@latin UTF-8$' /etc/locale.gen)" "1" || bad "a modifier: $?"
is "...whose twin keeps its modifier" "$(cat /usr/lib/locale/sr_RS.utf8@english-latin/karchy-source)" "sr_RS@latin"
$helper sr_RS >/dev/null
is "...apart from the Cyrillic format's" "$(cat /usr/lib/locale/sr_RS.utf8@english/karchy-source) $(cat /usr/lib/locale/sr_RS.utf8@english-latin/karchy-source)" "sr_RS sr_RS@latin"
is "...which writes its own dates" "$(LOCPATH=/usr/lib/locale LANG=C LC_TIME=sr_RS.UTF-8@english-latin date -d 2026-12-03 '+%A %B')" "Thursday December"
$helper en_GB.UTF-8 >/dev/null
is "an English format has no twin" "$([[ -e /usr/lib/locale/en_GB.utf8@english ]] && echo twin)" ""
rm -rf /usr/lib/locale/fr_FR.utf8@english
clear_log
$helper fr_FR.UTF-8
is "a format there without its twin: the twin is built, nothing compiled" "$(log)$(ls /usr/lib/locale/fr_FR.utf8@english)" "karchy-source
LC_TIME"
: >/usr/lib/locale/fr_FR.utf8@english/LC_TIME
/usr/lib/karchy/locale-english-names --refresh
is "refresh (after a glibc update): every twin built again" "$(LOCPATH=/usr/lib/locale LANG=C LC_TIME=fr_FR.UTF-8@english date -d 2026-12-03 '+%x %B')" "03/12/2026 December"
mkdir /usr/lib/locale/xx_YY.utf8@english && echo "xx_YY.UTF-8" >/usr/lib/locale/xx_YY.utf8@english/karchy-source
/usr/lib/karchy/locale-english-names --refresh
is "...and one whose format glibc no longer has goes" "$([[ -e /usr/lib/locale/xx_YY.utf8@english ]] && echo there)" ""
# A twin an earlier build shared between sr_RS and sr_RS@latin: the Cyrillic
# format's again, and the Latin one gets its own.
rm -rf /usr/lib/locale/sr_RS.utf8@english-latin
echo sr_RS@latin >/usr/lib/locale/sr_RS.utf8@english/karchy-source
/usr/lib/karchy/locale-english-names --refresh
is "...and a shared twin is split" "$(cat /usr/lib/locale/sr_RS.utf8@english/karchy-source) $(cat /usr/lib/locale/sr_RS.utf8@english-latin/karchy-source)" "sr_RS sr_RS@latin"
for arg in xx_YY '../etc' 'de_DE.UTF-8 UTF-8' '' '--help'; do
  /usr/lib/karchy/locale-english-names "$arg" 2>/dev/null; code=$?
  is "locale-english-names refuses [$arg]" "$code" "64"
done
for arg in xx_YY de_DE '../etc' 'de_DE.UTF-8 UTF-8' '' '-h'; do
  $helper "$arg" 2>/dev/null; code=$?
  is "the helper refuses [$arg]" "$code" "64"
done
$helper de_DE.UTF-8 extra 2>/dev/null; is "...and two arguments" "$?" "64"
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
region_env_with() { env -i HOME=$HOME XDG_CONFIG_HOME=$XDG_CONFIG_HOME PATH=/usr/bin "$@" sh -c '. /usr/lib/karchy/region-env.sh; echo "${LC_TIME:-none} ${LC_NUMERIC:-none} ${LC_MONETARY:-none} ${LC_MEASUREMENT:-none} ${LC_PAPER:-none} ${karchy_region:-clean}"' 2>/dev/null; }
is "no format: nothing set" "$(region_env)" "none none none none none clean"
datetime format de_DE.UTF-8 >/dev/null
is "a format: the five, dates with English names" "$(region_env)" "de_DE.UTF-8@english de_DE.UTF-8 de_DE.UTF-8 de_DE.UTF-8 de_DE.UTF-8 clean"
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
inherited() { env -i HOME=$HOME XDG_CONFIG_HOME=$XDG_CONFIG_HOME PATH=/usr/bin "$@" sh -c '. /usr/lib/karchy/region-env.sh; echo "${LC_TIME:-none} ${LC_PAPER:-none} ${KARCHY_REGION:-none}"' 2>/dev/null; }
is "default again: what it set is undone" "$(inherited LC_TIME=de_DE.UTF-8 LC_PAPER=de_DE.UTF-8 KARCHY_REGION=de_DE.UTF-8)" "none none none"
is "...the twin too" "$(inherited LC_TIME=de_DE.UTF-8@english LC_PAPER=de_DE.UTF-8 KARCHY_REGION=de_DE.UTF-8)" "none none none"
is "...but not the person's own" "$(inherited LC_TIME=en_DK.UTF-8 LC_PAPER=de_DE.UTF-8 KARCHY_REGION=de_DE.UTF-8)" "en_DK.UTF-8 none none"
is "...nor without a mark of its own" "$(inherited LC_TIME=de_DE.UTF-8)" "de_DE.UTF-8 none none"
printf 'format=en_GB.UTF-8\n' >"$conf"
is "another format replaces the old" "$(inherited LC_TIME=de_DE.UTF-8 KARCHY_REGION=de_DE.UTF-8)" "en_GB.UTF-8 en_GB.UTF-8 en_GB.UTF-8"
printf 'format=$(touch /run/t/ran)\n' >"$conf"
region_env >/dev/null
is "the file is read, never run" "$([[ -e $t/ran ]] && echo ran)" ""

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
