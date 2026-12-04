#!/bin/bash
# Settings › Users' root helper: what it turns away, and what it says about
# this computer. Runs as an ordinary user on any Linux machine with accounts
# in /etc/passwd; it never changes one.
# Usage: tests/users-settings.sh [helper]
#   from a checkout:   tests/users-settings.sh system/users/users-settings
#   on an install:     tests/users-settings.sh            (/usr/lib/karchy)
# A request that is not one it takes exits 64; one it refuses 65, with a
# sentence on stderr and nothing on stdout; a good one fails only for not
# being root (77), since the request is judged before who is asking. `check`
# gives the same judgement and exits 0 for a good request. It never sends a
# good request as root: as root only the refusals are run.
helper=${1:-/usr/lib/karchy/users-settings}
fails=0
scratch=$(mktemp)
ok() { echo "ok   $1"; }
bad() { echo "FAIL $1"; fails=1; }

# expect <name> <exit> <words stderr must hold, or ""> [arguments...]
expect() {
  local name=$1 want=$2 words=$3 code=0 out err
  shift 3
  out=$("$helper" "$@" 2>"$scratch" </dev/null) || code=$?
  err=$(<"$scratch")
  if ((code == want)) && [[ -z $out ]] && [[ -z $words || $err == *"$words"* ]]; then ok "$name"
  else bad "$name: exit $code (want $want), stdout [$out], stderr [$err]"; fi
}

[[ -x $helper ]] || { echo "no helper at $helper"; exit 2; }
me=$(id -un)
free=karchytest$$
free=${free:0:32}

# Not a request.
expect "no request" 64 usage:
expect "a verb alone" 64 usage: add
expect "an unknown verb" 64 usage: delete "$me"
expect "status with more" 64 usage: status now
expect "check alone" 64 usage: check
expect "too many arguments" 64 usage: add "$free" standard "A Name" more
expect "a role that isn't one" 64 usage: add "$free" owner
expect "a role that isn't one, for role" 64 usage: role "$me" root
expect "a home choice that isn't one" 64 usage: remove "$me" shred
expect "autologin without on or off" 64 usage: autologin maybe
expect "autologin with more" 64 usage: autologin on "$me"
expect "an option as an account" 64 usage: remove --force
expect "the home choice is gone: removing always deletes" 64 usage: remove "$me" keep-home
expect "a path as an account" 64 usage: reset-password /etc/shadow
expect "a path through an account" 64 usage: full-name ../root "A Name"
expect "shell text as an account" 64 usage: role 'x;id' admin
expect "a picture without set or remove" 64 usage: picture "$me"
expect "a picture with another word" 64 usage: picture "$me" crop

# A new account's name: the installer's rule.
expect "a name in capitals" 65 "lowercase letters" add Sam standard
expect "a name starting with a digit" 65 "lowercase letters" add 1sam standard
expect "a name with a space" 65 "lowercase letters" add "sam i" standard
expect "an empty name" 65 "lowercase letters" add "" standard
expect "a name with shell text" 65 "lowercase letters" add 'sam;id' standard
expect "an option as a new name" 65 "lowercase letters" add --system standard
expect "a name of 33 characters" 65 "lowercase letters" add aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa standard
expect "root as a new name" 65 "the system uses" add root admin
expect "a group's name as a new name" 65 "the system uses" add wheel standard
expect "a service's name as a new name" 65 "the system uses" add systemd-coredump standard
expect "a name that has an account ($me)" 65 "already has an account" add "$me" standard

# A full name: nothing that splits a passwd line.
expect "a full name with a colon" 65 "full name" add "$free" standard "a:b"
expect "a full name with a comma" 65 "full name" add "$free" standard "Example, Sam"
expect "a full name with =" 65 "full name" full-name "$me" "a=b"
expect "a full name with a line break" 65 "full name" full-name "$me" $'Sam\nroot:x:0:0'
expect "a full name of 81 characters" 65 "full name" full-name "$me" "$(printf 'a%.0s' {1..81})"

# Accounts that aren't a person's.
expect "removing root" 65 "not a person" remove root
expect "a password for root" 65 "not a person" reset-password root
expect "a role for a service account" 65 "not a person" role nobody admin
expect "removing nobody in particular" 65 "not a person" remove "$free"
expect "a picture for root" 65 "not a person" picture root set

# Yourself.
expect "removing yourself" 65 "signed in with" remove "$me"
expect "your own role" 65 "your own role" role "$me" standard
expect "your own password" 65 "Security" reset-password "$me"

# check judges without doing; without it, a good request needs root.
code=0
out=$("$helper" check add "$free" standard "Sam Example" 2>&1 </dev/null) || code=$?
if ((code == 0)) && [[ -z $out ]]; then ok "check: a good new account"; else bad "check add: exit $code [$out]"; fi
code=0
out=$("$helper" check autologin off 2>&1 </dev/null) || code=$?
if ((code == 0)) && [[ -z $out ]]; then ok "check: automatic sign-in off"; else bad "check autologin off: exit $code [$out]"; fi
expect "check refuses as the call would" 65 "signed in with" check remove "$me"
if ((EUID != 0)); then
  expect "a good new account, not as root" 77 "root" add "$free" standard "Sam Example"
  expect "a good name change, not as root" 77 "root" full-name "$me" "Sam Example"
  expect "automatic sign-in off, not as root" 77 "root" autologin off
  expect "a picture, not as root" 77 "root" picture "$me" remove
fi
if getent passwd "$free" >/dev/null; then bad "an account named $free exists after the checks"; else ok "no account was made"; fi

# status: who is here, and what each account allows.
if command -v jq >/dev/null; then
  status=$("$helper" status 2>"$scratch") || bad "status failed: $(<"$scratch")"
  if jq -e --arg me "$me" '
      .you == $me and (.encrypted | type) == "boolean" and (.autologin.on | type) == "boolean"
      and ([.users[] | select(.you)] | length) == 1
      and ([.users[] | select(.you)][0] | .name == $me and .cannotRemove != "" and .cannotChangeRole != "")
      and ([.users[] | select(.uid < 1000 or .uid > 59999)] | length) == 0' <<<"$status" >/dev/null
  then ok "status: you, once, and neither removable nor demotable by yourself"
  else bad "status: $status"; fi
  if ((EUID != 0)) && [[ $(jq '.users | length' <<<"$status") == 1 ]]; then
    if jq -e '.users[0].cannotRemove | test("signed in with")' <<<"$status" >/dev/null; then ok "status: the only person can't be removed"; else bad "status: $status"; fi
  fi
  # Automatic sign-in can be turned on exactly when status gives no reason.
  code=0
  "$helper" check autologin on >/dev/null 2>&1 </dev/null || code=$?
  reason=$(jq -r .autologin.cannotTurnOn <<<"$status")
  if { ((code == 0)) && [[ -z $reason ]]; } || { ((code == 65)) && [[ -n $reason ]]; }; then ok "automatic sign-in: status and the check agree"
  else bad "autologin on: exit $code, status says [$reason]"; fi
else
  echo "skip status (no jq)"
fi

# The rules between several people, and the one file automatic sign-in
# writes, in a made-up /etc: a user namespace where this user plays root and
# an overlay stands over /etc, so nothing of the machine's is read as
# another person's or written at all. Skipped where the kernel doesn't allow
# that. /run is empty there but for udev's records (lsblk reads a disk's
# encryption from them): room for the helper's lock, and no logind, so nobody
# counts as signed in. /etc/greetd is an empty folder of the sandbox's own
# (an installed one belongs to an account the namespace doesn't have), and so
# are /etc/karchy, /etc/credstore and /etc/pam.d, which holds a passwd file
# as shadow ships it. PKEXEC_UID says who is asking, as pkexec does.
# tests/keyring-login.sh runs what these files mean for the keyring, with the
# disk's encryption made up too.
sandbox=$(mktemp -d)
# (The overlay leaves a work folder nobody may read.)
trap 'rm -f "$scratch"; chmod -R u+rwx "$sandbox" 2>/dev/null; rm -rf "$sandbox"' EXIT
mkdir -p "$sandbox/upper" "$sandbox/work" "$sandbox/udev"
# shellcheck disable=SC2016 # expanded by the inner shell
inside='
  mount -t overlay overlay -o "lowerdir=/etc,upperdir=$1/upper,workdir=$1/work" /etc || exit 90
  mount --bind /run/udev "$1/udev" && mount -t tmpfs tmpfs /run && mkdir /run/udev &&
    mount --bind "$1/udev" /run/udev || exit 90
  mkdir -p /etc/greetd && mount -t tmpfs tmpfs /etc/greetd || exit 90
  for made in /etc/karchy /etc/credstore /etc/pam.d; do
    mkdir -p "$made" && mount -t tmpfs tmpfs "$made" || exit 90
  done
  printf "#%%PAM-1.0\nauth\t\tinclude\t\tsystem-auth\naccount\t\tinclude\t\tsystem-auth\npassword\tinclude\t\tsystem-auth\n" >/etc/pam.d/passwd
  shift
  exec bash "$@"'
if ! unshare -rm bash -c "$inside" _ "$sandbox" -c true 2>/dev/null; then
  echo "skip the made-up /etc (no user namespace with an overlay here)"
  # A check that didn't run must not pass where nobody reads the output.
  [[ -z ${CI:-} ]] || fails=1
else
  cat >"$sandbox/cases" <<'CASES'
helper=$1
fails=0
ok() { echo "ok   $1"; }
bad() { echo "FAIL $1"; fails=1; }
groups() { rm -f /etc/group; echo "$1" >/etc/group; }
# as <uid> <name> <exit> <words> [arguments...]
as() {
  local uid=$1 name=$2 want=$3 words=$4 code=0 err
  shift 4
  err=$(PKEXEC_UID=$uid "$helper" "$@" 2>&1 >/dev/null </dev/null) || code=$?
  if ((code == want)) && [[ -z $words || $err == *"$words"* ]]; then ok "$name"; else bad "$name: exit $code (want $want) [$err]"; fi
}
accounts() {
  rm -f /etc/passwd
  {
    echo "root:x:0:0::/root:/usr/bin/bash"
    echo "greeter:x:960:960::/:/usr/bin/nologin"
    echo "svc:x:1150:1150:A service::/usr/bin/nologin"
    printf '%s\n' "$@"
  } >/etc/passwd
}
config() {
  printf '%s\n' "# a comment at the top" "[terminal]" "vt = 1" "" "$@" \
    "[default_session]" 'command = "/usr/lib/karchy/greeter"' 'user = "greeter"' >/etc/greetd/config.toml
}
initial=("[initial_session]" 'command = "/usr/lib/karchy/session"' 'user = "ada"' "")
ada="ada:x:1100:1100:Ada Example,,,:/home/ada:/usr/bin/fish"
sam="sam:x:1101:1101::/home/sam:/usr/bin/fish"
pat="pat:x:1102:1102:Pat:/home/pat:/usr/bin/bash"

# Two people, one administrator.
accounts "$ada" "$sam"
groups "wheel:x:998:ada"
config "${initial[@]}"
status=$(PKEXEC_UID=1100 "$helper" status)
if jq -e '.you == "ada" and .admin and (.users | map(.name) == ["ada", "sam"])
    and .users[0].fullName == "Ada Example" and .users[0].admin and (.users[1].admin | not)
    and .autologin.on and .autologin.user == "ada" and .autologin.cannotTurnOn != ""
    and .users[1].cannotRemove == "" and .users[1].cannotChangeRole == ""' <<<"$status" >/dev/null
then ok "status: two people, the service accounts left out"; else bad "status: $status"; fi
as 1100 "the administrator removes the other person" 0 "" check remove sam
as 1100 "the administrator makes the other one too" 0 "" check role sam admin
as 1100 "the administrator resets the other's password" 0 "" check reset-password sam
as 1101 "the only administrator can't be removed" 65 "only administrator" check remove ada
as 1101 "the only administrator keeps the role" 65 "only administrator" check role ada standard
as 1101 "making an administrator one again is no change to refuse" 0 "" check role ada admin
as 1100 "no second automatic sign-in with two people" 65 "" check autologin on
as 1100 "a taken name, as another person asks" 65 "already has an account" check add sam standard
as 1100 "a service account's name" 65 "the system uses" check add svc standard

# Automatic sign-in off: the [initial_session] part goes, and a login at the
# sign-in screen is sent through karchy's PAM service (the keyring, D-142).
before='# a comment at the top
[terminal]
vt = 1

[general]
service = "karchy-login"

[default_session]
service = "greetd"
command = "/usr/lib/karchy/greeter"
user = "greeter"'
as 1100 "automatic sign-in off" 0 "" autologin off
if [[ $(</etc/greetd/config.toml) == "$before" ]]; then ok "the config lost its [initial_session] and gained the login service, nothing else"
else bad "the config after off: $(</etc/greetd/config.toml)"; fi
[[ -f /etc/karchy/keyring-login-password ]] && ok "off marks keyrings as opening with the login password" || bad "no keyring mark after off"
[[ $(grep -c pam_oo7 /etc/pam.d/passwd) == 1 ]] && ok "passwd changes the keyring too" || bad "passwd file: $(</etc/pam.d/passwd)"
[[ $(PKEXEC_UID=1100 "$helper" status | jq -r .autologin.on) == false ]] && ok "status: automatic sign-in is off" || bad "status still says on"
as 1100 "automatic sign-in off again changes nothing" 0 "" autologin off
[[ $(</etc/greetd/config.toml) == "$before" ]] && ok "the config is the same after a second off" || bad "a second off changed the config"
[[ $(grep -c pam_oo7 /etc/pam.d/passwd) == 1 ]] && ok "...and the passwd file" || bad "passwd file after a second off: $(</etc/pam.d/passwd)"
# Service lines someone wrote are theirs.
config "[general]" 'service = "mine"' ""
sed -i 's/^user = "greeter"$/&\nservice = "other"/' /etc/greetd/config.toml
as 1100 "automatic sign-in off with service lines there" 0 "" autologin off
[[ $(grep -c '^service' /etc/greetd/config.toml) == 2 ]] && grep -qxF 'service = "mine"' /etc/greetd/config.toml &&
  grep -qxF 'service = "other"' /etc/greetd/config.toml && ok "service lines that are there are kept" || bad "service lines: $(</etc/greetd/config.toml)"
config
as 1100 "automatic sign-in off again" 0 "" autologin off

# A second administrator: either can go, neither by their own hand.
accounts "$ada" "$sam" "$pat"
groups "wheel:x:998:ada,pat"
as 1102 "with two administrators one removes the other" 0 "" check remove ada
as 1102 "...or takes the role" 0 "" check role ada standard
as 1102 "...but not their own" 65 "your own role" check role pat standard
as 1102 "...and not themselves" 65 "signed in with" check remove pat

# One person: the only account stays, and automatic sign-in is theirs to set
# where the disk is encrypted.
accounts "$ada"
groups "wheel:x:998:ada"
as 1101 "the only account can't be removed" 65 "only account" check remove ada
status=$(PKEXEC_UID=1100 "$helper" status)
if [[ $(jq -r .encrypted <<<"$status") == true ]]; then
  # (Their keyring still has its key: nobody signed in since it went off.)
  echo "a-key-as-keyring-key-makes-them-0000000000000=" >/etc/credstore/karchy.keyring.1100
  as 1100 "automatic sign-in on" 0 "" autologin on
  status=$(PKEXEC_UID=1100 "$helper" status)
  if jq -e '.autologin.on and .autologin.user == "ada"' <<<"$status" >/dev/null &&
    [[ $(grep -c '^\[initial_session\]' /etc/greetd/config.toml) == 1 ]] &&
    grep -qxF 'command = "/usr/lib/karchy/session"' /etc/greetd/config.toml &&
    [[ $(grep -c '^\[default_session\]' /etc/greetd/config.toml) == 1 ]]
  then ok "the config logs ada in, and keeps its login screen"; else bad "the config after on: $(</etc/greetd/config.toml)"; fi
  as 1100 "automatic sign-in on again" 0 "" autologin on
  [[ $(grep -c '^\[initial_session\]' /etc/greetd/config.toml) == 1 ]] && ok "one [initial_session] after a second on" || bad "a second on added another part"
  as 1100 "and off" 0 "" autologin off
  [[ $(</etc/greetd/config.toml) == "$before" ]] && ok "off again gives the same config" || bad "the config after on and off: $(</etc/greetd/config.toml)"
else
  as 1100 "no automatic sign-in without disk encryption" 65 "isn't encrypted" check autologin on
  jq -e '.autologin.cannotTurnOn | test("encrypted")' <<<"$status" >/dev/null && ok "status says why" || bad "status: $status"
  echo "skip automatic sign-in on (this machine's disk is not encrypted)"
fi

# A config that isn't root's own file, or has no sign-in screen, is left alone.
config "${initial[@]}"
sed -i '/default_session/d' /etc/greetd/config.toml
sum=$(sha256sum </etc/greetd/config.toml)
as 1100 "a config without a sign-in screen is not written" 1 "no sign-in screen" autologin off
mv /etc/greetd/config.toml /etc/greetd/real.toml && ln -s real.toml /etc/greetd/config.toml
as 1100 "a config that is a link is not written" 1 "not a regular file" autologin off
[[ $(sha256sum </etc/greetd/real.toml) == "$sum" ]] && ok "both were left as they were" || bad "a refused config was changed"
exit "$fails"
CASES
  unshare -rm bash -c "$inside" _ "$sandbox" "$sandbox/cases" "$(realpath "$helper")" || fails=1
fi

# The account picture and the sign-in screen's layouts (D-290, D-291):
# /usr/lib/karchy/account-profile beside the helper. As a user it turns away
# what isn't a request and needs root for the rest; then, in a user namespace
# where this user plays root, with a made-up /etc and an empty /var/lib, what
# it writes and refuses, and users-settings handing an administrator's
# change on to it (the checkout's copy stands at its installed path there).
profile=$(dirname "$helper")/account-profile
if [[ ! -x $profile ]]; then
  bad "no account-profile beside $helper"
else
  pexpect() { local saved=$helper; helper=$profile; expect "$@"; helper=$saved; }
  pexpect "profile: no request" 64 usage:
  pexpect "profile: a picture without set or remove" 64 usage: picture
  pexpect "profile: a layout with shell text" 64 usage: layouts 'us;id'
  pexpect "profile: a layout with a space" 64 usage: layouts "de nodeadkeys"
  pexpect "profile: nine layouts" 65 "At most 8" layouts us de fr it es pt nl se "fi"
  pexpect "profile: forget needs a person named" 64 usage: forget
  if ((EUID != 0)); then
    pexpect "profile: your layouts, not as root" 77 "root" layouts us de
    pexpect "profile: your picture, not as root" 77 "root" picture remove
  fi
  code=0
  err=$(PKEXEC_UID=1000 "$profile" --user "$me" picture remove 2>&1 </dev/null) || code=$?
  if ((code == 65)) && [[ $err == *"your own"* ]]; then ok "profile: --user through pkexec is refused"
  else bad "profile: --user with PKEXEC_UID: exit $code [$err]"; fi

  psandbox=$(mktemp -d)
  mkdir -p "$psandbox/etc-upper" "$psandbox/etc-work" "$psandbox/lib-upper/karchy" "$psandbox/lib-work"
  cp "$profile" "$psandbox/lib-upper/karchy/account-profile"
  [[ -e $psandbox/lib-upper/karchy/users-settings ]] || cp "$helper" "$psandbox/lib-upper/karchy/users-settings"
  # shellcheck disable=SC2016 # expanded by the inner shell
  pinside='
    mount -t overlay overlay -o "lowerdir=/etc,upperdir=$1/etc-upper,workdir=$1/etc-work" /etc || exit 90
    mount -t overlay overlay -o "lowerdir=/usr/lib,upperdir=$1/lib-upper,workdir=$1/lib-work" /usr/lib || exit 90
    mount -t tmpfs tmpfs /var/lib || exit 90
    mount -t tmpfs tmpfs /run || exit 90
    shift
    exec bash "$@"'
  if ! unshare -rm bash -c "$pinside" _ "$psandbox" -c true 2>/dev/null; then
    echo "skip the account picture as root (no user namespace with an overlay here)"
    [[ -z ${CI:-} ]] || fails=1
  else
    cat >"$psandbox/cases" <<'CASES'
helper=$1
profile=/usr/lib/karchy/account-profile
fails=0
ok() { echo "ok   $1"; }
bad() { echo "FAIL $1"; fails=1; }
# run <name> <exit> <words> <uid or -> [arguments...]: stdin is the caller's
run() {
  local name=$1 want=$2 words=$3 uid=$4 code=0 err
  shift 4
  if [[ $uid == - ]]; then err=$(env -u PKEXEC_UID "$@" 2>&1 >/dev/null) || code=$?
  else err=$(PKEXEC_UID=$uid "$@" 2>&1 >/dev/null) || code=$?; fi
  if ((code == want)) && [[ -z $words || $err == *"$words"* ]]; then ok "$name"; else bad "$name: exit $code (want $want) [$err]"; fi
}
# A PNG's signature and header, <width> <height> as 8 hex digits each.
png() { printf '\x89PNG\r\n\x1a\n\x00\x00\x00\x0dIHDR'; printf "$(sed 's/../\\x&/g' <<<"$1$2")"; printf '\x08\x06\x00\x00\x00'; }
rm -f /etc/passwd /etc/group
{
  echo "root:x:0:0::/root:/usr/bin/bash"
  echo "svc:x:1150:1150::/:/usr/bin/nologin"
  echo "ada:x:1100:1100:Ada Example:/home/ada:/usr/bin/fish"
  echo "sam:x:1101:1101::/home/sam:/usr/bin/fish"
} >/etc/passwd
echo "wheel:x:998:ada" >/etc/group
icons=/var/lib/AccountsService/icons
signin=/var/lib/karchy/sign-in

png 00000100 00000100 >/run/good.png
run "your own picture" 0 "" 1101 "$profile" picture set </run/good.png
cmp -s /run/good.png "$icons/sam" && ok "it is kept byte for byte" || bad "the picture: $(od -c "$icons/sam" 2>&1 | head -2)"
[[ $(stat -c '%a %u' "$icons/sam" "$icons") == $'644 0\n755 0' ]] && ok "readable by the sign-in screen, root's" || bad "modes: $(stat -c '%n %a %u' "$icons/sam" "$icons")"
echo "not a picture" | run "a file that isn't a PNG" 65 "not a PNG" 1101 "$profile" picture set
png 00000800 00000100 | run "a picture 2048 wide" 65 "1024 pixels" 1101 "$profile" picture set
{ png 00000100 00000100; head -c 1100000 /dev/zero; } | run "a picture over 1 MB" 65 "larger than 1 MB" 1101 "$profile" picture set
cmp -s /run/good.png "$icons/sam" && ok "a refused picture leaves the one there" || bad "a refused picture changed it"
[[ -z $(find "$icons" -name ".*") ]] && ok "and no half-written file" || bad "left: $(ls -a "$icons")"
run "a service account's picture" 65 "not a person" 1150 "$profile" picture set </run/good.png
run "your own picture taken away" 0 "" 1101 "$profile" picture remove
[[ ! -e $icons/sam ]] && ok "it is gone" || bad "still there"
ln -s /etc/shadow "$icons/sam"
run "a link in its place is not written through" 1 "not a file of root's" 1101 "$profile" picture set </run/good.png
[[ -L $icons/sam ]] && ok "the link is left as it was" || bad "the link was replaced"
rm -f "$icons/sam"

run "your layouts" 0 "" 1101 "$profile" layouts us de:nodeadkeys
[[ $(grep -v '^#' "$signin/sam.layouts") == $'XKBLAYOUT=us,de\nXKBVARIANT=,nodeadkeys' ]] && ok "the file pairs layouts and variants" || bad "layouts: $(cat "$signin/sam.layouts")"
[[ $(stat -c '%a' "$signin/sam.layouts") == 644 ]] && ok "readable by the sign-in screen" || bad "mode: $(stat -c %a "$signin/sam.layouts")"
run "one layout" 0 "" 1101 "$profile" layouts us
[[ $(grep -v '^#' "$signin/sam.layouts") == "XKBLAYOUT=us" ]] && ok "no variant line for none" || bad "layouts: $(cat "$signin/sam.layouts")"
run "no layouts: the install's again" 0 "" 1101 "$profile" layouts
[[ ! -e $signin/sam.layouts ]] && ok "the file is gone" || bad "still there"

# An administrator changes another person's picture through users-settings.
run "an administrator sets another's picture" 0 "" 1100 "$helper" picture sam set </run/good.png
cmp -s /run/good.png "$icons/sam" && ok "it is that person's" || bad "sam has no picture"
status=$(PKEXEC_UID=1100 "$helper" status)
jq -e '(.users[] | select(.name == "sam") | .picture | test("^/var/lib/AccountsService/icons/sam[?][0-9]+$"))
  and (.users[] | select(.name == "ada") | .picture == "")' <<<"$status" >/dev/null &&
  ok "status names the picture with its time" || bad "status: $status"
run "an administrator takes it away" 0 "" 1100 "$helper" picture sam remove
[[ ! -e $icons/sam ]] && ok "it is gone" || bad "still there"
run "root forgets a removed account" 0 "" - "$profile" --user sam forget </dev/null

# Settings › Users' own command, as the page runs it for your own picture
# (pkexec stood in for): it says it worked, and the PNG it made on the way
# is gone afterwards.
page=${2:-}
if [[ -x $page ]] && command -v magick >/dev/null; then
  mkdir -p /run/stub /run/tmp
  printf '#!/bin/bash\ncat >/dev/null\n' >/run/stub/pkexec && chmod 755 /run/stub/pkexec
  magick -size 40x30 xc:orange /run/pic.png
  code=0
  err=$(TMPDIR=/run/tmp PATH=/run/stub:$PATH "$page" picture "$(id -un)" /run/pic.png 2>&1) || code=$?
  ((code == 0)) && [[ -z $err ]] && ok "the page's command: your picture" || bad "the page's command: exit $code [$err]"
  [[ -z $(ls -A /run/tmp) ]] && ok "the page's command leaves no file" || bad "left behind: $(ls -A /run/tmp)"
else
  echo "skip the page's command (no checkout beside the helper, or no ImageMagick)"
fi
exit "$fails"
CASES
    page=$(realpath "$(dirname "$helper")/../../bin/karchy-settings-users" 2>/dev/null)
    unshare -rm bash -c "$pinside" _ "$psandbox" "$psandbox/cases" "$(realpath "$helper")" "${page:-}" || fails=1
  fi
  chmod -R u+rwx "$psandbox" 2>/dev/null
  rm -rf "$psandbox"
fi

# karchy-password-changed, which Security's "changed …" reads: the system's
# record is a UTC day, shown as a local date that is never in the future.
# changed_is <name> <expected> <time zone> <now, UTC> <recorded day>
changed=$(dirname "$helper")/../../bin/karchy-password-changed
[[ -x $changed ]] || changed=$(command -v karchy-password-changed)
changed_is() {
  local name=$1 want=$2 got
  got=$(TZ=$3 KARCHY_NOW=$(date -u -d "$4" +%s) KARCHY_PASSWORD_STATUS="$me P $5 0 99999 7 -1" "$changed" 2>&1)
  if [[ $got == "$want" ]]; then ok "password changed: $name"; else bad "password changed: $name: want [$want] got [$got]"; fi
}
if [[ -x $changed ]]; then
  changed_is "an evening west of UTC, changed just now: today, not tomorrow" 2026-11-19 America/New_York 2026-11-20T01:30:00Z 2026-11-20
  changed_is "the same change a day later" 2026-11-20 America/New_York 2026-11-21T01:30:00Z 2026-11-20
  changed_is "a morning east of UTC, changed just now: today, not yesterday" 2026-11-21 Australia/Sydney 2026-11-20T21:30:00Z 2026-11-20
  changed_is "weeks ago: the recorded day" 2026-11-01 America/New_York 2026-11-20T01:30:00Z 2026-11-01
  changed_is "at UTC: the recorded day" 2026-11-20 UTC 2026-11-20T12:00:00Z 2026-11-20
  changed_is "an account without a date" "" UTC 2026-11-20T12:00:00Z ""
else
  bad "karchy-password-changed was not found"
fi

((fails == 0)) && echo "users-settings: all as expected"
exit "$fails"
