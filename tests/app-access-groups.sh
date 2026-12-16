#!/bin/bash
# Who gets a group that amounts to root (docker, libvirt; D-200 (11), D-204):
# only an approval of the full-control prompt
# (/usr/lib/karchy/app-access-full-control) gives one, to an administrator
# as to a standard account. Quick install's own approval (app-packages,
# kept for a few minutes) installs the app and leaves such a group alone;
# an ordinary group (wireshark) comes with either.
#
# Runs as an ordinary user and changes nothing on the machine: the helpers
# run in a user namespace where this user plays root, over /etc, /usr/bin,
# /usr/lib and /usr/share overlays, with made-up pacman, usermod and
# systemctl that write to /run/t/log.
# Usage: tests/app-access-groups.sh
# shellcheck disable=SC2016 # the quoted scripts are for the inner shell
set -u
root=$(cd "$(dirname "$0")/.." && pwd)
for needed in jq unshare getent; do
  command -v "$needed" >/dev/null || { echo "app-access-groups: $needed is needed"; exit 2; }
done

sandbox=$(mktemp -d)
trap 'chmod -R u+rwx "$sandbox" 2>/dev/null; rm -rf "$sandbox"' EXIT
S=$sandbox
mkdir -p "$S"/{etc,bin,lib,share}.{up,work} "$S/lib.up/karchy" "$S/share.up/karchy/default/karchy"
for helper in app-access app-access-full-control app-packages; do
  install -m755 "$root/system/packages/$helper" "$S/lib.up/karchy/$helper"
done
install -m644 "$root/default/karchy/quick-install.json" "$S/share.up/karchy/default/karchy/quick-install.json"

# An administrator (ada, in wheel) and a standard account (bob).
{ awk -F: '$3 < 1000 || $3 >= 60000' /etc/passwd; printf '%s\n' 'ada:x:1000:1000::/home/ada:/bin/bash' 'bob:x:1001:1001::/home/bob:/bin/bash'; } >"$S/etc.up/passwd"
{ grep -vE '^(wheel|docker|libvirt|wireshark|ada|bob):' /etc/group; printf '%s\n' 'wheel:x:998:ada' 'docker:x:970:' 'libvirt:x:971:' \
  'wireshark:x:972:' 'ada:x:1000:' 'bob:x:1001:'; } >"$S/etc.up/group"

stub() { cat >"$S/bin.up/$1" && chmod 755 "$S/bin.up/$1"; }
# pacman: the packages in /run/t/installed are installed; an install
# succeeds.
stub pacman <<'STUB'
#!/bin/bash
printf 'pacman %s\n' "$*" >>/run/t/log
case $1 in
  -Qq | -Qeq)
    for p in "${@:2}"; do
      [[ $p != -- ]] && grep -qxF -- "$p" /run/t/installed && echo "$p"
    done
    exit 0
    ;;
  -T) exit 0 ;;
esac
exit 0
STUB
stub usermod <<'STUB'
#!/bin/bash
echo "usermod $*" >>/run/t/log
STUB
for program in systemctl systemd-inhibit modprobe; do
  stub "$program" <<'STUB'
#!/bin/bash
echo "${0##*/} $*" >>/run/t/log
STUB
done

inside='
  mount -t tmpfs tmpfs /run || exit 90
  mkdir -p /run/t /run/s && mount --bind "$1" /run/s || exit 90
  S=/run/s; shift
  for dir in etc:/etc lib:/usr/lib share:/usr/share bin:/usr/bin; do
    mount -t overlay overlay -o "lowerdir=${dir#*:},upperdir=$S/${dir%%:*}.up,workdir=$S/${dir%%:*}.work" "${dir#*:}" || exit 90
  done
  cd / && exec env -i PATH=/usr/bin S="$S" "$@"'
if ! unshare -rm bash -c "$inside" _ "$S" true 2>/dev/null; then
  echo "skip app-access-groups (no user namespace with an overlay here)"
  [[ -z ${CI:-} ]] || exit 1
  exit 0
fi

cat >"$S/cases" <<'CASES'
set -u
fails=0
ok() { echo "ok   $1"; }
bad() { echo "FAIL $1"; fails=1; }
is() { if [[ $2 == "$3" ]]; then ok "$1"; else bad "$1: got [$2], want [$3]"; fi; }
printf '%s\n' docker docker-compose docker-buildx karchy-app-docker virt-manager wireshark-qt >/run/t/installed
jq -r '.apps[] | select(.id == "wireshark") | .packages[0]' /usr/share/karchy/default/karchy/quick-install.json >>/run/t/installed
# as <uid> <command...>: run as pkexec would, for that account; what it
# printed, and the groups it added.
as() {
  local uid=$1 out
  shift
  : >/run/t/log
  out=$(env -i PATH=/usr/bin PKEXEC_UID="$uid" "$@" 2>/dev/null | grep -vE '^(queued|working) ' | paste -sd';' -)
  echo "$out | $(grep '^usermod' /run/t/log | paste -sd';' -)"
}
for who in "1000 an administrator" "1001 a standard account"; do
  uid=${who%% *} kind=${who#* }
  name=$(getent passwd "$uid" | cut -d: -f1)
  is "$kind: Quick install's approval installs Docker and leaves its group alone" \
    "$(as "$uid" /usr/lib/karchy/app-packages install docker)" "done docker | "
  is "$kind: Quick install's approval leaves libvirt alone" \
    "$(as "$uid" /usr/lib/karchy/app-packages install virtual-machine-manager)" "done virtual-machine-manager | "
  is "$kind: Set up for me through the ordinary action leaves docker alone" \
    "$(as "$uid" /usr/lib/karchy/app-access grant docker)" "approval docker docker | "
  is "$kind: needs says docker takes the full-control prompt" \
    "$(env -i PATH=/usr/bin PKEXEC_UID="$uid" /usr/lib/karchy/app-access needs docker | jq -c .docker)" \
    '{"groups":["docker"],"fullControl":true,"ranges":false,"signIn":false}'
  is "$kind: the full-control install adds docker" \
    "$(as "$uid" /usr/lib/karchy/app-access-full-control install docker)" "done docker | usermod -aG docker -- $name"
  is "$kind: the full-control grant adds libvirt" \
    "$(as "$uid" /usr/lib/karchy/app-access-full-control grant virtual-machine-manager)" \
    "added virtual-machine-manager libvirt | usermod -aG libvirt -- $name"
  is "$kind: an ordinary group comes with Quick install's approval" \
    "$(as "$uid" /usr/lib/karchy/app-access grant wireshark)" "added wireshark wireshark | usermod -aG wireshark -- $name"
done
exit "$fails"
CASES

unshare -rm bash -c "$inside" _ "$S" bash /run/s/cases
fails=$?
((fails == 0)) && echo "app-access-groups: all as expected"
exit "$fails"
