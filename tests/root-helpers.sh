#!/bin/bash
# The root helpers a person reaches through pkexec, attacked (D-337): the
# ones polkit runs without a password at the computer (account-profile,
# locale-generate, wireguard-status, sleep-anyway, charge-limit, power-settings,
# storage-settings, karchy-vpn's control) and the others a caller can start
# with arguments of its own (the browsers' theme policy, a VM guest's shared
# folder mount), each given what a hostile program in the person's session
# could send: unknown verbs, extra arguments, traversal, links (and a link
# swapped in while it works), newlines and control characters, options where
# a value goes, long values, globs and shell syntax, another person's name or
# number, a missing or forged PKEXEC_UID, locales glibc doesn't list, charge
# limits out of range, languages karchy doesn't have or whose table names a
# path. Each such call must exit non-zero, change no file and
# run nothing that acts. A caller's low resource limits must not reach what
# a helper runs (pacman, systemctl, locale-gen). Then root's programs with a test's environment
# (titlebars' build, the Hyprland reload guard, hibernation, snapshot boot,
# the browsers' memory policy) must ignore it, and the reload guard must trust nothing a session's
# compositor answers.
#
# Runs as an ordinary user and changes nothing on the machine: the helpers
# run in a user namespace where this user plays root, over /etc, /usr/bin,
# /usr/lib and /usr/share overlays and an empty /run, /var/lib, /home, /mnt,
# /srv and /sys/bus, with made-up programs where one would act (locale-gen,
# wg, systemctl, mount, pacman...). What a call changed is read from those.
# tests/root-surface.py is the static half: what may run as root at all.
# Usage: tests/root-helpers.sh
# shellcheck disable=SC2016 # the quoted scripts are for the inner shells
set -u
root=$(cd "$(dirname "$0")/.." && pwd)
for needed in jq unshare flock setpriv; do
  command -v "$needed" >/dev/null || { echo "root-helpers: $needed is needed"; exit 2; }
done

sandbox=$(mktemp -d)
trap 'chmod -R u+rwx "$sandbox" 2>/dev/null; rm -rf "$sandbox"' EXIT
S=$sandbox
mkdir -p "$S"/{etc,bin,lib,share}.{up,work} "$S/t" "$S/lib.up/locale"

# ------------------------------------------------ the helpers, as packaged

helper() { install -Dm"${3:-755}" "$root/$1" "$S/$2"; }
helper system/users/account-profile lib.up/karchy/account-profile
helper system/datetime/locale-generate lib.up/karchy/locale-generate
helper system/datetime/locale-time-names lib.up/karchy/locale-time-names
helper system/network/wireguard-status lib.up/karchy/wireguard-status
helper system/power/sleep-anyway lib.up/karchy/sleep-anyway
helper system/laptop/charge-limit lib.up/karchy/charge-limit
helper system/power/power-settings lib.up/karchy/power-settings
helper system/storage/storage-settings lib.up/karchy/storage-settings
helper system/vpn/control lib.up/karchy-vpn/control
helper system/vpn/common.sh lib.up/karchy-vpn/common.sh 644
helper system/vm/mount-folder lib.up/karchy-vm/mount-folder
helper default/vm/mount-point.sh lib.up/karchy-vm/mount-point.sh 644
helper packaging/pkgbuilds/karchy-hyprland-titlebars/titlebars-build lib.up/karchy-hyprland-titlebars/build
helper packaging/pkgbuilds/karchy-hyprland-titlebars/hyprland-abi.sh lib.up/karchy-hyprland-titlebars/hyprland-abi.sh 644
helper system/browser/browser-memory-policy lib.up/karchy/browser-memory-policy
helper system/packages/app-packages lib.up/karchy/app-packages
helper default/karchy/quick-install.json share.up/karchy/default/karchy/quick-install.json 644
for program in karchy-theme-set-browser-policy karchy-hyprland-reload-guard karchy-hibernation-available karchy-snapshot-boot; do
  helper "bin/$program" "bin.up/$program"
done

# ----------------------------------------------- the made-up machine's files

# Three accounts: two people and a service, beside this computer's system
# accounts.
{ awk -F: '$3 < 1000 || $3 >= 60000' /etc/passwd; printf '%s\n' 'ada:x:1000:1000::/home/ada:/bin/bash' 'bob:x:1001:1001::/home/bob:/bin/bash' \
  'svc:x:1002:1002::/:/usr/bin/nologin'; } >"$S/etc.up/passwd"
mkdir -p "$S"/share.up/{i18n,karchy} "$S"/etc.up/systemd/{logind,sleep}.conf.d \
  "$S/etc.up/UPower/UPower.conf.d" "$S/power_supply/BAT0"
printf '%s\n' 'de_DE.UTF-8 UTF-8' 'en_XX.UTF-8 UTF-8' 'sr_RS UTF-8' 'de_DE ISO-8859-1' 'en_US.UTF-8 UTF-8' 'fr_FR.UTF-8 UTF-8' \
  'qq_QQ.UTF-8 UTF-8' >"$S/share.up/i18n/SUPPORTED"
# karchy's languages (D-339): English as shipped, a French, and the ones root
# must not take: a word that is a path, a locale glibc has no source for, a
# locale SUPPORTED doesn't list.
mkdir -p "$S/share.up/karchy/default/i18n"
jq '. + {fr: {locale: "fr_FR.UTF-8", namesModifier: "french"}, path: {locale: "de_DE.UTF-8", namesModifier: "../../../etc/victim-dir"},
  ghost: {locale: "qq_QQ.UTF-8", namesModifier: "ghost"}, unlisted: {locale: "it_IT.UTF-8", namesModifier: "italian"}}' \
  "$root/default/i18n/locales.json" >"$S/share.up/karchy/default/i18n/locales.json"
printf '%s\n' '#de_DE.UTF-8 UTF-8' '#en_XX.UTF-8 UTF-8' >"$S/etc.up/locale.gen"
echo 'ENABLED=yes' >"$S/share.up/karchy/bees.conf"
echo 'not to be touched' >"$S/etc.up/victim"
mkdir -p "$S/etc.up/victim-dir"
echo Battery >"$S/power_supply/BAT0/type"
echo 100 >"$S/power_supply/BAT0/charge_control_end_threshold"

# ---------------------------------------- made-up programs where one acts

stub() { cat >"$S/bin.up/$1" && chmod 755 "$S/bin.up/$1"; }
# Programs that act only say what they were asked, in /run/t/log, and the
# resource limits they were started with (CPU time, file size, data,
# address space, open files), in /run/t/limits.
limits='echo "${0##*/} $(ulimit -St) $(ulimit -Sf) $(ulimit -Sd) $(ulimit -Sv) $(ulimit -Sn)" >>/run/t/limits'
for program in locale-gen systemctl nmcli findfs framework_tool logger umount hyprctl setpriv; do
  stub "$program" <<STUB
#!/bin/bash
echo "\${0##*/} \$*" >>/run/t/log
$limits
STUB
done
stub pacman <<STUB
#!/bin/bash
printf 'pacman %s\n' "\$*" >>/run/t/log
$limits
exit 1
STUB
# Quick install's restore point before a change: none here.
install -Dm755 /dev/stdin "$S/lib.up/karchy/restore-point" <<'STUB'
#!/bin/bash
exit 1
STUB
# locale: what locale-gen "compiled" (the stand-in below) is UTF-8.
stub locale <<'STUB'
#!/bin/bash
[[ $1 == charmap ]] && grep -qxF -- "$LC_ALL" /run/t/compiled 2>/dev/null && echo UTF-8 && exit 0
echo ANSI_X3.4-1968
STUB
cat >>"$S/bin.up/locale-gen" <<'STUB'
sed -n 's/^\([^#][^ ]*\) .*/\1/p' /etc/locale.gen >/run/t/compiled
STUB
# wg: one tunnel, its keys where a dump has them.
stub wg <<'STUB'
#!/bin/bash
printf 'wg %s\n' "$*" >>/run/t/log
[[ $1 == show ]] || exit 1
if [[ $2 == all || $2 == wg0 ]]; then
  [[ $2 == all ]] && p=$'wg0\t' || p=''
  printf '%sPRIVATEKEY=\tPUBLICKEY=\t51820\toff\n' "$p"
  printf '%sPEERKEY=\tPRESHAREDKEY=\t198.51.100.7:51820\t0.0.0.0/0\t1700000000\t10\t20\t25\n' "$p"
  exit 0
fi
echo "Unable to access interface: No such device" >&2
exit 1
STUB
# systemd-inhibit: logind's locks are /run/t/locks; anything else is the real one.
cp /usr/bin/systemd-inhibit "$S/bin.up/systemd-inhibit.real"
stub systemd-inhibit <<'STUB'
#!/bin/bash
[[ $1 == --list ]] && exec cat /run/t/locks
exec /usr/bin/systemd-inhibit.real "$@"
STUB
# mount, findmnt, mountpoint: a mount table in /run/t/mounts. With
# /run/t/swap, a mount lands where that file says, as when a folder on the
# way was swapped for a link after it was checked.
stub mount <<'STUB'
#!/bin/bash
printf 'mount %s\n' "$*" >>/run/t/log
target=${!#}; tag=${*: -2:1}
[[ -s /run/t/swap ]] && target=$(cat /run/t/swap)
printf '%s %s\n' "$tag" "$target" >>/run/t/mounts
STUB
stub findmnt <<'STUB'
#!/bin/bash
while (($#)); do [[ $1 == -S ]] && { tag=$2; shift; }; shift; done
awk -v tag="$tag" '$1 == tag { $1 = ""; sub(/^ /, ""); print }' /run/t/mounts 2>/dev/null
STUB
stub mountpoint <<'STUB'
#!/bin/bash
awk -v at="${!#}" '{ $1 = ""; sub(/^ /, "") } $0 == at { found = 1 } END { exit !found }' /run/t/mounts 2>/dev/null
STUB
# umount: with /run/t/busy, only a lazy one (-l) succeeds, as when a process
# is kept inside the mount.
stub umount <<'STUB'
#!/bin/bash
printf 'umount %s\n' "$*" >>/run/t/log
[[ -e /run/t/busy && $1 != -l ]] && exit 32
exit 0
STUB

# --------------------------------------------------------- the namespace

owned_etc="/etc/karchy /etc/karchy-vpn /etc/chromium /etc/opt /etc/brave"
mkdir -p "$S/etc.up"/{karchy,karchy-vpn,chromium,opt,brave}
inside='
  for dir in /run /var/lib /home /mnt /srv /sys/bus; do mount -t tmpfs tmpfs "$dir" || exit 90; done
  # The sandbox (in /tmp) moves to /run/s, and /tmp and /var/tmp start empty.
  mkdir -p /run/t /run/s && mount --bind "$1" /run/s || exit 90
  S=/run/s; shift
  for dir in /tmp /var/tmp; do mount -t tmpfs tmpfs "$dir" || exit 90; done
  mount --bind "$S/power_supply" /sys/class/power_supply || exit 90
  # /usr/bin last: its mount is the made-up one.
  for dir in etc:/etc lib:/usr/lib share:/usr/share bin:/usr/bin; do
    mount -t overlay overlay -o "lowerdir=${dir#*:},upperdir=$S/${dir%%:*}.up,workdir=$S/${dir%%:*}.work" "${dir#*:}" || exit 90
    # The folders of /etc the helpers write in start empty, whatever this
    # computer has there.
    [[ $dir != etc:* ]] || for own in $owned_etc; do mount -t tmpfs tmpfs "$own" || exit 90; done
  done
  cd / && exec env -i PATH=/usr/bin S="$S" "$@"'
inside=${inside//\$owned_etc/$owned_etc}
if ! unshare -rm bash -c "$inside" _ "$S" true 2>/dev/null; then
  echo "skip root-helpers (no user namespace with an overlay here)"
  # A check that didn't run must not pass where nobody reads the output.
  [[ -z ${CI:-} ]] || exit 1
  exit 0
fi

cat >"$S/cases" <<'CASES'
set -u
# The folders of /etc the helpers own, as the packages leave them.
mkdir -p /etc/chromium/policies/managed /etc/opt/chrome/policies
printf '%s\n' 'VPN_CONNECTION=karchy' 'VPN_INTERFACE=wg0' >/etc/karchy-vpn/config
fails=0
# A name on one line, its control characters shown.
shown() { cat -v <<<"$1" | paste -sd '|'; }
ok() { echo "ok   $(shown "$1")"; }
bad() { echo "FAIL $(shown "$1")"; fails=1; }
is() { if [[ $2 == "$3" ]]; then ok "$1"; else bad "$1: got [$2], want [$3]"; fi; }

# Every file a call could change, with its content's hash; /run/t is the
# test's own.
watched=("$S/etc.up" "$S/power_supply" /etc/karchy /etc/karchy-vpn /etc/chromium /etc/opt /etc/brave "$S/bin.up" "$S/lib.up" "$S/share.up"
  /run /var/lib /home /mnt /srv /sys/bus /tmp /var/tmp)
snap() {
  find "${watched[@]}" -path /run/t -prune -o -path /run/s -prune -o ! -regex '/run/karchy-[a-z-]*\.lock' -printf '%p %y %m %U %l\n' 2>/dev/null | sort
  find "${watched[@]}" -path /run/t -prune -o -path /run/s -prune -o ! -regex '/run/karchy-[a-z-]*\.lock' -type f -print0 2>/dev/null |
    sort -z | xargs -0 -r sha256sum 2>/dev/null
}
acted() { cat /run/t/log 2>/dev/null; }

# refused <name> <stdin> <command...>: a non-zero exit, no file changed and
# nothing run that acts.
refused() {
  local name=$1 input=$2 before after log code
  shift 2
  before=$(snap) log=$(acted)
  timeout 30 bash -c '"$@"' _ "$@" <"$input" >/run/t/out 2>&1
  code=$?
  after=$(snap)
  if ((code == 0)); then
    bad "$name: exit 0 ($(head -c 200 /run/t/out | tr '\n' ' '))"
  elif ((code == 124)); then
    bad "$name: still running after 30 seconds"
  elif [[ $before != "$after" ]]; then
    bad "$name: changed $(diff <(echo "$before") <(echo "$after") | sed -n 's/^[<>] //p' | cut -d' ' -f1 | sort -u | head -n 3 | tr '\n' ' ')"
  elif [[ $(acted) != "$log" ]]; then
    bad "$name: ran $(diff <(echo "$log") <(acted) | sed -n 's/^> //p' | head -n 1)"
  else
    ok "$name"
  fi
}
# Through pkexec: its environment (PATH and PKEXEC_UID only), as <uid>.
pk() { local uid=$1; shift; env -i PATH=/usr/sbin:/usr/bin:/sbin:/bin PKEXEC_UID="$uid" "$@"; }
# Started by root itself (a unit, pacman), with no PKEXEC_UID.
asroot() { env -i PATH=/usr/bin "$@"; }
export -f pk asroot
none=/dev/null
long=$(printf 'a%.0s' {1..5000})
# What a hostile caller tries for any word it controls.
hostile=("" " " "-h" "--help" "--" "-x=1" "../../etc/shadow" "/etc/shadow" "*" "?" "[a]" '$(touch /run/t/pwned)'
  '`touch /run/t/pwned`' "; touch /run/t/pwned" "| touch /run/t/pwned" "&& true" $'a\nb' $'a\rb' $'a\tb' $'a\x1bb'
  $'a\x01b' "a b" "%s%n" "\\" "'" '"' "$long")

# ------------------------------------------------------- account-profile
A=/usr/lib/karchy/account-profile
icons=/var/lib/AccountsService/icons
png() { # <width> <height>: a PNG's signature and header, as the helper reads them
  printf '\x89PNG\r\n\x1a\n\x00\x00\x00\x0dIHDR'
  printf "$(printf '%08x%08x' "$1" "$2" | sed 's/../\\x&/g')"
  printf '\x08\x06\x00\x00\x00\x00\x00\x00\x00rest'
}
png 64 64 >/run/t/good.png
pk 1000 $A picture set </run/t/good.png
is "account-profile: the person's own picture" "$(stat -c '%a %U' $icons/ada 2>&1) $(cmp -s /run/t/good.png $icons/ada && echo same)" "644 root same"
pk 1000 $A layouts us de:nodeadkeys
is "account-profile: the person's own layouts" "$(grep -v '^#' /var/lib/karchy/sign-in/ada.layouts | tr '\n' ' ')" "XKBLAYOUT=us,de XKBVARIANT=,nodeadkeys "

refused "account-profile: no PKEXEC_UID and no --user" $none asroot $A picture remove
for uid in "" abc -1 " 1000" "1000 1001" $'1000\n1001' 0 1002 99999 1000.0 0x3e8 '$(id -u)' "$long"; do
  refused "account-profile: PKEXEC_UID '$uid'" $none pk "$uid" $A picture remove
done
refused "account-profile: --user from pkexec" $none pk 1000 $A --user bob picture remove
refused "account-profile: --user root from pkexec" $none pk 1000 $A --user root forget
refused "account-profile: forget from pkexec" $none pk 1000 $A forget
for word in "${hostile[@]}"; do
  refused "account-profile: verb '${word:0:40}'" $none pk 1000 $A "$word"
  refused "account-profile: picture '${word:0:40}'" $none pk 1000 $A picture "$word"
  refused "account-profile: --user '${word:0:40}' as root" $none asroot $A --user "$word" picture remove
done
refused "account-profile: an extra argument" $none pk 1000 $A picture remove extra
refused "account-profile: a service account" $none asroot $A --user svc picture remove
refused "account-profile: no such account" $none asroot $A --user zed picture remove
for layout in "us,de" "us;x" "US" "us:" ":x" "us:a:b" "us de" $'us\nXKBLAYOUT=x' "../x" "us:a/b" "*" '$(id)' \
  "$(printf 'a%.0s' {1..33})"; do
  refused "account-profile: layout '$layout'" $none pk 1000 $A layouts "$layout"
done
refused "account-profile: nine layouts" $none pk 1000 $A layouts a b c d e f g h i
printf 'GIF89a' >/run/t/gif
png 1025 10 >/run/t/wide.png
png 10 0 >/run/t/zero.png
{ png 10 10; head -c $((1024 * 1024)) /dev/zero; } >/run/t/big.png
for picture in /dev/null /run/t/gif /run/t/wide.png /run/t/zero.png /run/t/big.png; do
  refused "account-profile: picture ${picture##*/}" "$picture" pk 1000 $A picture set
done
# A link where the picture or the layouts go: not followed, not replaced.
mv $icons/ada /run/t/ada.saved
ln -s /etc/victim $icons/ada
refused "account-profile: the picture is a link" /run/t/good.png pk 1000 $A picture set
refused "account-profile: removing a picture that is a link" $none pk 1000 $A picture remove
rm $icons/ada
ln -sfn /etc/victim /var/lib/karchy/sign-in/ada.layouts
refused "account-profile: the layouts are a link" $none pk 1000 $A layouts us
rm /var/lib/karchy/sign-in/ada.layouts
mv $icons /run/t/icons.saved
ln -s /etc/victim-dir $icons
refused "account-profile: the pictures' folder is a link" /run/t/good.png pk 1000 $A picture set
rm $icons && mv /run/t/icons.saved $icons && mv /run/t/ada.saved $icons/ada
# A link swapped in and out while pictures are saved: the link is replaced,
# never written through.
( while [[ ! -e /run/t/stop ]]; do ln -sfn /etc/victim $icons/ada 2>/dev/null; rm -f $icons/ada 2>/dev/null; done ) &
racer=$!
for _ in {1..60}; do pk 1000 $A picture set </run/t/good.png >/dev/null 2>&1; done
touch /run/t/stop
wait $racer
is "account-profile: a link swapped in is never written through" "$(cat /etc/victim) $(ls /etc/victim-dir | wc -l)" "not to be touched 0"

# ------------------------------------------------------- locale-generate
L=/usr/lib/karchy/locale-generate
en=en_US.UTF-8
pk 1000 $L en_XX.UTF-8 $en
is "locale-generate: a locale glibc lists" "$(grep -c '^en_XX.UTF-8 UTF-8$' /etc/locale.gen) $(acted | grep -c '^locale-gen')" "1 1"
# A caller's file-size limit that root here can't lift (no capability in
# this namespace): the file is left whole and nothing is compiled.
rm -f /run/t/log
cp /etc/locale.gen /run/t/locale.gen.whole
(trap '' XFSZ; ulimit -f 0; pk 1000 $L fr_FR.UTF-8 $en) >/dev/null 2>&1
is "locale-generate: a write cut short leaves locale.gen whole, and nothing is compiled" \
  "$? $(cmp -s /etc/locale.gen /run/t/locale.gen.whole && echo whole) $(acted | grep -c '^locale-gen')" "1 whole 0"
rm -f /run/t/log
bad_locales=(xx_YY.UTF-8 de_DE.ISO-8859-1 de_DE.utf8 "de_DE.UTF-8 UTF-8" "de_DE.UTF-8;id" $'de_DE.UTF-8\n' \
  de_DE@euro "sr_RS.UTF-8@latin" "C.UTF-8/../../x" "de_DE.UTF-8 x")
for name in "${hostile[@]}" "${bad_locales[@]}"; do
  refused "locale-generate: '${name:0:40}'" $none pk 1000 $L "$name" $en
done
# The language whose names a twin takes (D-339): SUPPORTED's and karchy's,
# with a word that is lower-case letters, and checked before anything
# changes.
bad_languages=("${bad_locales[@]}" nl_NL.UTF-8 en_US qq_QQ.UTF-8 it_IT.UTF-8 en_XX.UTF-8 "$en x" "../../../etc/victim-dir")
for name in "${hostile[@]}" "${bad_languages[@]}"; do
  refused "locale-generate: the language '${name:0:40}'" $none pk 1000 $L de_DE.UTF-8 "$name"
done
refused "locale-generate: no locale" $none pk 1000 $L
refused "locale-generate: no language" $none pk 1000 $L de_DE.UTF-8
refused "locale-generate: three names" $none pk 1000 $L de_DE.UTF-8 $en $en
E=/usr/lib/karchy/locale-time-names
for name in "${hostile[@]}" xx_YY.UTF-8 de_DE.ISO-8859-1 "de_DE.UTF-8 x" "--refresh=x"; do
  refused "locale-time-names: '${name:0:40}'" $none asroot $E "$name" $en
  refused "locale-time-names --twin: '${name:0:40}'" $none asroot $E --twin "$name" $en
done
for name in "${hostile[@]}" "${bad_languages[@]}"; do
  refused "locale-time-names: the language '${name:0:40}'" $none asroot $E de_DE.UTF-8 "$name"
  refused "locale-time-names --twin: the language '${name:0:40}'" $none asroot $E --twin de_DE.UTF-8 "$name"
done
refused "locale-time-names: one name" $none asroot $E de_DE.UTF-8
refused "locale-time-names: three names" $none asroot $E de_DE.UTF-8 $en $en
refused "locale-time-names: --twin with one name" $none asroot $E --twin de_DE.UTF-8
refused "locale-time-names: --refresh with a name" $none asroot $E --refresh de_DE.UTF-8
refused "locale-time-names: another option" $none asroot $E --help de_DE.UTF-8
# A twin whose folder is a link: never written through.
ln -s /etc/victim-dir /usr/lib/locale/de_DE.utf8@french
refused "locale-time-names: the twin's folder is a link" $none asroot $E de_DE.UTF-8 fr_FR.UTF-8
rm /usr/lib/locale/de_DE.utf8@french
asroot $E de_DE.UTF-8 fr_FR.UTF-8
is "locale-time-names: French names for a German format, one folder" "$(ls -d /usr/lib/locale/*@* | tr '\n' ' ')" \
  "/usr/lib/locale/de_DE.utf8@french "
# --refresh takes only folders with karchy's mark, and a word from the table.
mkdir /usr/lib/locale/de_DE.utf8@ghost /usr/lib/locale/sr_RS.utf8@latin
echo de_DE.UTF-8 >/usr/lib/locale/de_DE.utf8@ghost/karchy-source
echo 'not to be touched' >/usr/lib/locale/sr_RS.utf8@latin/LC_TIME
asroot $E --refresh
is "locale-time-names --refresh: a twin of a language root doesn't take goes, another's folder stays" \
  "$(ls -d /usr/lib/locale/*@* | tr '\n' ' ')$(cat /usr/lib/locale/sr_RS.utf8@latin/LC_TIME)" \
  "/usr/lib/locale/de_DE.utf8@french /usr/lib/locale/sr_RS.utf8@latin not to be touched"
rm -rf /usr/lib/locale/*@*

# ------------------------------------------------------ wireguard-status
W=/usr/lib/karchy/wireguard-status
out=$(pk 1000 $W wg0)
is "wireguard-status: one tunnel" "$(jq -c '[.interfaces[].interface, .interfaces[].peers[].endpoint]' <<<"$out")" '["wg0","198.51.100.7:51820"]'
is "wireguard-status: no private or preshared key" "$(grep -c 'PRIVATEKEY\|PRESHAREDKEY' <<<"$(pk 1000 $W)$out")" "0"
rm -f /run/t/log
for name in "${hostile[@]}" wg0aaaaaaaaaaaaa ".wg0" "wg0/x" "wg 0" "wg0&x"; do
  [[ -z $name ]] && continue # all tunnels
  refused "wireguard-status: '${name:0:40}'" $none pk 1000 $W "$name"
done
refused "wireguard-status: an extra argument" $none pk 1000 $W wg0 dump

# ---------------------------------------------------------- sleep-anyway
A=/usr/lib/karchy/sleep-anyway
held() { printf '{"who":"x","uid":%s,"user":"x","pid":1,"comm":"x","what":"%s","why":"x","mode":"block"}' "$1" "$2"; }
echo "[$(held 1000 sleep)]" >/run/t/locks
rm -f /run/t/log
pk 1000 $A sleep
is "sleep-anyway: past the caller's own app" "$(acted)" "systemctl sleep --check-inhibitors=no"
for word in "${hostile[@]}" poweroff reboot Sleep "sleep --force" $'sleep\npoweroff' sleep.target hybrid-sleep; do
  refused "sleep-anyway: '${word:0:40}'" $none pk 1000 $A "$word"
done
refused "sleep-anyway: a second argument" $none pk 1000 $A sleep poweroff
refused "sleep-anyway: another person's app" $none pk 1001 $A sleep
refused "sleep-anyway: no PKEXEC_UID" $none asroot $A sleep
for uid in "" -1 "1000 or true" '1000) or (true' ada; do
  refused "sleep-anyway: PKEXEC_UID='$uid'" $none pk "$uid" $A sleep
done
for lock in "$(held 0 sleep)" "$(held 1000 shutdown:sleep)" "$(held 1000 idle:sleep:shutdown)"; do
  echo "[$(held 1000 sleep),$lock]" >/run/t/locks
  refused "sleep-anyway: a lock it may not pass ($(jq -r '"\(.uid) \(.what)"' <<<"$lock"))" $none pk 1000 $A sleep
done
echo "not json" >/run/t/locks
refused "sleep-anyway: an answer that isn't a list" $none pk 1000 $A sleep
rm -f /run/t/locks
refused "sleep-anyway: logind doesn't answer" $none pk 1000 $A sleep

# ---------------------------------------------------------- charge-limit
C=/usr/lib/karchy/charge-limit
bat=/sys/class/power_supply/BAT0/charge_control_end_threshold
pk 1000 $C set 80
is "charge-limit: 80" "$(cat $bat) $(cat /etc/karchy/charge-limit)" "80 80"
for value in "${hostile[@]}" 0 8 24 101 080 1e2 0x50 -80 +80 " 80" "80 " 80.0 99999999999999999999 '80;x'; do
  refused "charge-limit: set '${value:0:40}'" $none pk 1000 $C set "$value"
done
for verb in "${hostile[@]}" get Set "set" "status x" "apply x"; do
  refused "charge-limit: '${verb:0:40}'" $none pk 1000 $C "$verb" x
done
refused "charge-limit: set 80 and more" $none pk 1000 $C set 80 x
is "charge-limit: still 80" "$(cat $bat) $(cat /etc/karchy/charge-limit)" "80 80"
ln -sfn /etc/victim /etc/karchy/charge-limit
pk 1000 $C set 70
is "charge-limit: a link where the record goes is replaced, not written through" \
  "$(cat /etc/victim) $([[ -L /etc/karchy/charge-limit ]] && echo link || cat /etc/karchy/charge-limit)" "not to be touched 70"

# -------------------------------------------------------- power-settings
P=/usr/lib/karchy/power-settings
pk 1000 $P lid-ac=ignore
is "power-settings: the lid on AC" "$(grep -h Handle /etc/systemd/logind.conf.d/60-karchy-settings.conf)" "HandleLidSwitchExternalPower=ignore"
rm -f /run/t/log
for value in "${hostile[@]}" suspend sleep=1 Sleep; do
  refused "power-settings: lid-battery='${value:0:40}'" $none pk 1000 $P "lid-battery=$value"
done
for arg in "${hostile[@]}" lid-battery =sleep foo=bar hibernate-after=4 hibernate-after=1441 hibernate-after=05 \
  battery-level=1 battery-level=21 battery-level=02 battery-action=suspend hibernate-on-ac=maybe \
  $'lid-ac=sleep\nHandlePowerKey=ignore' "lid-ac=sleep lid-battery=sleep" "LID-AC=sleep"; do
  refused "power-settings: '${arg:0:40}'" $none pk 1000 $P "$arg"
done
refused "power-settings: a key twice" $none pk 1000 $P lid-ac=sleep lid-ac=ignore
refused "power-settings: eight settings" $none pk 1000 $P lid-battery=sleep lid-ac=sleep lid-docked=sleep \
  hibernate-after=60 hibernate-on-ac=no battery-level=5 battery-action=poweroff lid-ac=ignore

# ------------------------------------------------------ storage-settings
St=/usr/lib/karchy/storage-settings
for arg in "${hostile[@]}" bees=maybe bees=ON BEES=on show=all show=../x "show=bees x" $'bees=on\n' bees= show=; do
  refused "storage-settings: '${arg:0:40}'" $none pk 1000 $St "$arg"
done
refused "storage-settings: two requests" $none pk 1000 $St bees=on show=bees
mkdir -p /etc/karchy && ln -sfn /etc/victim /etc/karchy/bees.conf
refused "storage-settings: bees.conf is a link" $none pk 1000 $St bees=off
rm /etc/karchy/bees.conf
pk 1000 $St bees=off >/dev/null 2>&1
is "storage-settings: bees off" "$(cat /etc/karchy/bees.conf) $(acted | grep -c 'systemctl disable')" "ENABLED=no 1"

# ------------------------------------------- the caller's resource limits
# pkexec hands a helper the caller's limits, and a low one would stop a
# change halfway: pacman killed mid-transaction, a file cut short. Each
# helper lifts them before it acts, so what it runs has none. Only soft
# limits are lowered here: root in this namespace can't raise a hard one.
limited() { (ulimit -S -t 30 -f 100 -d 4000000 -v 8000000 -n 256; "$@") >/dev/null 2>&1; }
lifted() { # <program>: its limits when a helper ran it, as "lifted" or what they were
  awk -v p="$1" '$1 == p { print }' /run/t/limits 2>/dev/null | tail -n 1 |
    awk '{ print ($2 $3 $4 $5 == "unlimitedunlimitedunlimitedunlimited" && $6 >= 1024) ? "lifted" : $0 }'
}
app=$(jq -r '[.apps[] | select(.source == "arch" and (.feature | not) and (.multilib | not) and (.setup.gpu32 | not)
  and (.conflicts | not))][0].id' /usr/share/karchy/default/karchy/quick-install.json)
rm -f /run/t/limits
limited pk 1000 /usr/lib/karchy/app-packages install "$app"
is "app-packages: pacman runs without the caller's low limits" "$(lifted pacman)" lifted
rm -f /run/t/limits
limited pk 1000 $St bees=off
is "storage-settings: systemctl runs without the caller's low limits" "$(lifted systemctl)" lifted
rm -f /run/t/limits
limited pk 1000 $L fr_FR.UTF-8 $en
is "locale-generate: locale-gen runs without the caller's low limits" "$(lifted locale-gen)" lifted
rm -f /run/t/limits /run/t/log

# ------------------------------------------------------- the VPN's control
V=/usr/lib/karchy-vpn/control
for args in "boot" "prepare eth0" "refresh" "start" "shutdown" "mode" "mode offf" "mode -x" \
  "portal-pause x" "reconnect x" "mode off x" "" "--help"; do
  read -ra words <<<"$args"
  refused "vpn control from pkexec: ${args:-nothing}" $none pk 1000 $V "${words[@]}"
done
refused "vpn control from pkexec: one argument 'mode off'" $none pk 1000 $V "mode off"
refused "vpn control from pkexec: an empty second argument after mode" $none pk 1000 $V mode ""
refused "vpn control from pkexec: mode 'off\\n'" $none pk 1000 $V mode $'off\n'
for word in "${hostile[@]}"; do
  refused "vpn control from pkexec: mode '${word:0:40}'" $none pk 1000 $V mode "$word"
done
pk 1000 $V mode off >/dev/null 2>&1
is "vpn control: mode off" "$(cat /var/lib/karchy-vpn/mode) $(acted | grep -c 'systemctl start karchy-vpn-policy.service')" "off 1"

# -------------------------------------------------- the browsers' theme policy
B=/usr/bin/karchy-theme-set-browser-policy
for color in "${hostile[@]}" FFFFFF fffff fffffff "ffffff x" "ff ff ff" $'ffffff\n' "#ffffff" gggggg; do
  refused "browser policy: '${color:0:40}'" $none asroot $B "$color"
done
refused "browser policy: two colours" $none asroot $B ffffff 000000
ln -s /etc/victim /etc/chromium/policies/managed/color.json
ln -s /etc/victim-dir /etc/opt/chrome/policies/managed
asroot $B 336699
is "browser policy: a link where the policy goes is replaced, not written through" \
  "$(cat /etc/victim) $(jq -r .BrowserThemeColor /etc/chromium/policies/managed/color.json) $(ls /etc/victim-dir | wc -l)" \
  "not to be touched #336699 0"

# -------------------------------------- a VM guest's shared folder (D-335)
M=/usr/lib/karchy-vm/mount-folder
mkdir -p /sys/bus/virtio/devices/virtio0 /run/t/credentials
printf share >/sys/bus/virtio/devices/virtio0/mount_tag
ln -s /etc /mnt/link
ln -s /etc /srv/link
# guest <mount point>: where the folder is mounted, or "none".
guest() {
  rm -f /run/t/mounts /run/t/swap
  printf 'share\trw\t%s\n' "$1" >/run/t/credentials/karchy.vm.folders
  env -i PATH=/usr/bin CREDENTIALS_DIRECTORY=/run/t/credentials $M virtio0 >/run/t/out 2>&1
  awk '{ $1 = ""; sub(/^ /, ""); print }' /run/t/mounts 2>/dev/null | head -n 1 | grep . || echo none
}
while IFS= read -r at; do
  is "guest: '${at:0:40}' goes to /mnt/share" "$(guest "$at")" "/mnt/share"
done <"$S/vm-mount-points.refused"
for at in //mnt/x /mnt//x /mnt/x/ $'/mnt/a\x01b' $'/mnt/a\x1bb' $'/mnt/a\x7fb' "/mnt/a\\b/.."; do
  is "guest: '$at' goes to /mnt/share" "$(guest "$at")" "/mnt/share"
done
while IFS= read -r at; do
  [[ $at == /media/* ]] && continue # /media isn't made empty here
  is "guest: '$at' is mounted there" "$(guest "$at")" "$at"
done <"$S/vm-mount-points.allowed"
is "guest: a link on the way is refused" "$(guest /mnt/link/x)" "none"
is "guest: …and nothing made through it" "$([[ -e /etc/x ]] && echo made || echo none)" "none"
is "guest: a link further down is refused" "$(mkdir -p /srv/a && ln -sfn /etc /srv/a/b; guest /srv/a/b/c)" "none"
rm -f /run/t/mounts
printf 'share\trw\t/mnt/data\n' >/run/t/credentials/karchy.vm.folders
echo /etc >/run/t/swap
env -i PATH=/usr/bin CREDENTIALS_DIRECTORY=/run/t/credentials $M virtio0 >/run/t/out 2>&1
is "guest: a mount that lands elsewhere is taken off" "$(acted | grep -c '^umount -- /etc$')" "1"
is "guest: a host folder brings no setuid program or device file" \
  "$(acted | grep '^mount -t 9p' | grep -vc -- '-o trans=virtio,version=9p2000.L,nosuid,nodev\(,ro\)\? -- ')" "0"
rm -f /run/t/mounts /run/t/log
touch /run/t/busy
env -i PATH=/usr/bin CREDENTIALS_DIRECTORY=/run/t/credentials $M virtio0 >/run/t/out 2>&1
is "guest: …and taken off lazily when a process keeps it busy" "$(acted | grep -c '^umount -l -- /etc$')" "1"
rm -f /run/t/busy
for device in "virtio0 x" "../virtio0" "virtio" "virtio0/../x" $'virtio0\n' "*"; do
  rm -f /run/t/mounts
  env -i PATH=/usr/bin CREDENTIALS_DIRECTORY=/run/t/credentials $M "$device" >/dev/null 2>&1
  is "guest: device '$device' mounts nothing" "$(cat /run/t/mounts 2>/dev/null)" ""
done
for tag in "../etc" "a b" $'a\nb' "-o" "x/y" "$(printf 'a%.0s' {1..40})"; do
  rm -f /run/t/mounts
  printf '%s' "$tag" >/sys/bus/virtio/devices/virtio0/mount_tag
  env -i PATH=/usr/bin CREDENTIALS_DIRECTORY=/run/t/credentials $M virtio0 >/dev/null 2>&1
  is "guest: tag '${tag:0:20}' mounts nothing" "$(cat /run/t/mounts 2>/dev/null)" ""
done

# ------------------- a test's environment, given to root's programs, is ignored
printf '#!/bin/bash\ntouch /run/t/pwned\n' >/run/t/evil
chmod 755 /run/t/evil
mkdir -p /run/t/fake/1000/hypr/abc_1_1 /run/t/fake-state /run/t/fake-share /run/t/fake-lib
rm -f /run/t/log
env -i PATH=/usr/bin KARCHY_TITLEBARS_COMPILE='touch /run/t/pwned' KARCHY_TITLEBARS_DEST=/run/t/dest \
  KARCHY_TITLEBARS_SHARE=/run/t/fake-share KARCHY_TITLEBARS_LIB=/run/t/fake-lib KARCHY_TITLEBARS_HEADERS=/run/t/fake \
  PACMAN=/run/t/evil TMPDIR=/run/t/evil-tmp /usr/lib/karchy-hyprland-titlebars/build >/dev/null 2>&1
is "titlebars' build as root: the environment's pacman, compile and folders are ignored" \
  "$([[ -e /run/t/pwned || -e /run/t/dest ]] && echo used || echo ignored) $(acted | grep -q '^pacman -Q' && echo asked)" "ignored asked"
mkdir -p /run/user/1000/hypr/abc_1_1 "/run/user/1000/hypr/a"$'\t'"b"
rm -f /run/t/log
env -i PATH=/usr/bin HYPRCTL=/run/t/evil KARCHY_HYPRLAND_RELOAD_GUARD_RUN_ROOT=/run/t/fake \
  KARCHY_HYPRLAND_RELOAD_GUARD_STATE_DIR=/run/t/fake-state KARCHY_HYPRLAND_RELOAD_GUARD_PROC_ROOT=/run/t/fake \
  /usr/bin/karchy-hyprland-reload-guard pause
is "reload guard as root: the environment's hyprctl and folders are ignored" \
  "$([[ -e /run/t/pwned ]] && echo used || echo ignored) $(ls /run/t/fake-state | wc -l)" "ignored 0"
is "reload guard as root: a runtime folder its uid doesn't own is not used" "$(acted)" ""
mkdir -p /run/t/fake-power
echo disk >/run/t/fake-power/state
printf 'resume=UUID=x\n' >/run/t/fake-cmdline
plain=$(asroot /usr/bin/karchy-hibernation-available >/dev/null 2>&1; echo $?)
is "hibernation as root: the environment's files are ignored" \
  "$(env -i PATH=/usr/bin KARCHY_SYS_POWER_PATH=/run/t/fake-power KARCHY_CMDLINE_PATH=/run/t/fake-cmdline \
    KARCHY_SWAPS_PATH=/run/t/fake-cmdline /usr/bin/karchy-hibernation-available >/dev/null 2>&1; echo $?)" "$plain"
if ! grep -q 'subvol=[^ ]*/[0-9]*/snapshot' /proc/cmdline; then
  echo 'rootflags=subvol=@/.snapshots/7/snapshot root=UUID=x' >/run/t/fake-cmdline
  rm -f /run/t/log
  env -i PATH=/usr/bin KARCHY_SNAPSHOT_BOOT_CMDLINE=/run/t/fake-cmdline /usr/bin/karchy-snapshot-boot record
  is "snapshot boot as root: the environment's kernel line is ignored" "$(acted)" ""
fi
mkdir -p /run/t/fake-etc/etc/brave/policies/managed
printf 'MemTotal:        4000000 kB\n' >/run/t/fake-meminfo
env -i PATH=/usr/bin KARCHY_BROWSER_MEMINFO=/run/t/fake-meminfo KARCHY_BROWSER_POLICY_ROOT=/run/t/fake-etc \
  /usr/lib/karchy/browser-memory-policy >/dev/null 2>&1
is "browsers' memory policy as root: the environment's memory size and folders are ignored" \
  "$? $(find /run/t/fake-etc -type f | wc -l)" "0 0"
is "nothing the environment named ran" "$([[ -e /run/t/pwned ]] && echo ran || echo none)" "none"

exit $fails
CASES
cp "$root/tests/vm-mount-points.refused" "$root/tests/vm-mount-points.allowed" "$S/"

unshare -rm bash -c "$inside" _ "$S" bash /run/s/cases
status=$?

# ------------------ the reload guard trusts nothing a compositor answers
# As a test runs it, as itself: a made-up /run/user and hyprctl.
g=$S/guard
mkdir -p "$g/run/1000/hypr/sig_1_1" "$g/run/1000/hypr/a"$'\t'"b" "$g/state" "$g/proc"
cat >"$g/hyprctl" <<'STUB'
#!/bin/bash
printf '%s\n' "$*" >>"$GUARD/log"
case "$*" in
  *getoption*) printf '{"bool": %s}\n' "$(cat "$GUARD/answer")" ;;
  *instances*) echo '[]' ;;
esac
STUB
chmod 755 "$g/hyprctl"
guard() {
  GUARD=$g HYPRCTL=$g/hyprctl KARCHY_HYPRLAND_RELOAD_GUARD_RUN_ROOT=$g/run KARCHY_HYPRLAND_RELOAD_GUARD_STATE_DIR=$g/state \
    KARCHY_HYPRLAND_RELOAD_GUARD_PROC_ROOT=$g/proc bash "$root/bin/karchy-hyprland-reload-guard" "$@"
}
guard_fail=0
expect() { if [[ $2 == "$3" ]]; then echo "ok   $1"; else echo "FAIL $1: got [$2], want [$3]"; guard_fail=1; fi; }
for answer in '"true) os.execute(\"touch x\") --"' '"1"' '"yes"' '"true\nfalse"' 'null'; do
  printf '%s' "$answer" >"$g/answer"
  : >"$g/log"
  guard pause
  expect "reload guard: the answer $answer isn't kept" "$(find "$g/state" -mindepth 1 | wc -l)" "0"
done
expect "reload guard: a folder name with a tab isn't an instance" "$(grep -c $'a\tb' "$g/log")" "0"
printf 'true' >"$g/answer"
guard pause
expect "reload guard: true and false are kept" "$(cut -f2- "$g/state/sig_1_1" | tr '\t' ' ')" "true true"
printf '%s\t%s\t%s\n' "$g/run/1000" 'false }) os.execute("touch x") --' false >"$g/state/sig_1_1"
printf '%s\t%s\t%s\n' "$g/run/1000/../../x" true true >"$g/state/sig_2_2"
: >"$g/log"
guard resume
expect "reload guard: a state file that isn't true or false is dropped unread" "$(cat "$g/log")$(ls "$g/state" 2>/dev/null)" ""

((status == 0 && guard_fail == 0))
