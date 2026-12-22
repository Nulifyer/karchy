#!/bin/bash
# Who can use kept storage (D-203): what /usr/lib/karchy/kept-storage turns
# away and what it judges from /etc/fstab, and the fstab line of a data disk
# for each choice.
# Runs as a user and changes nothing: bad requests end as bad (exit 64),
# refused ones with a sentence (65), good ones pass `check` or stop at not
# being root (77).
# Usage: tests/kept-storage.sh [repo root]
set -uo pipefail
root=$(realpath "${1:-.}")
helper=$root/system/storage/kept-storage
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
fails=0
ok() { echo "ok   $1"; }
bad() { echo "FAIL $1"; fails=1; }
# is <name> <want exit> <want words in stderr> <arguments...>
is() {
  local name=$1 want=$2 words=$3 err code=0
  shift 3
  err=$("$helper" "$@" 2>&1 >/dev/null </dev/null) || code=$?
  if ((code == want)) && [[ $err == *"$words"* ]]; then ok "$name"; else bad "$name: exit $code [$err]"; fi
}

me=$(id -u)
export KARCHY_KEPT_FSTAB=$tmp/fstab
cat >"$KARCHY_KEPT_FSTAB" <<FSTAB
UUID=aaaa / btrfs rw,noatime 0 0
//nas/media /mnt/media cifs credentials=/etc/karchy/smb/nas-media-1.cred,uid=$me,gid=$me,file_mode=0700,dir_mode=0700,iocharset=utf8,nofail,x-gvfs-show 0 0 # karchy-kept-mount
//nas/theirs /mnt/theirs cifs credentials=/etc/karchy/smb/nas-theirs-1.cred,uid=59998,gid=59998,file_mode=0700,dir_mode=0700,nofail 0 0 # karchy-kept-mount
//nas/by\040hand /mnt/hand cifs credentials=/root/x,uid=$me 0 0
UUID=bbbb /mnt/data ext4 nofail,x-gvfs-show,noatime 0 2 # karchy-data-disk
FSTAB

is "no request" 64 usage:
is "an unknown verb" 64 usage: share-wipe /mnt/media
is "check alone" 64 usage: check
is "keep: no choice" 64 usage: share-keep //nas/new
is "keep: an unknown choice" 64 usage: share-keep //nas/new group
is "keep: no share" 64 usage: share-keep //nas me
is "keep: a folder under the share" 64 usage: share-keep //nas/a/b me
is "keep: an option in the share" 64 usage: share-keep "//nas/a,uid=0" me
is "keep: an option in the server" 64 usage: share-keep "//nas,x/a" me
is "keep: a line break in the share" 64 usage: share-keep $'//nas/a\n//x/y / cifs' me
is "keep: dot dot" 64 usage: share-keep //nas/.. me
is "keep: an extra argument" 64 usage: share-keep //nas/new me /etc/shadow
is "access: a folder outside /mnt" 64 usage: share-access /etc everyone
is "access: /mnt itself" 64 usage: share-access /mnt/ everyone
is "access: a way out of /mnt" 64 usage: share-access /mnt/../etc everyone
is "access: an unknown choice" 64 usage: share-access /mnt/media nobody
is "disk: an unknown choice" 64 usage: disk-access /mnt/data root
is "remove: an extra argument" 64 usage: share-remove /mnt/media --force

is "check: a new share" 0 "" check share-keep //nas/new me
is "check: a share with a space" 0 "" check share-keep "//nas/my files" everyone
is "check: my share again" 65 "kept already" check share-keep //nas/media me
is "check: someone else's share is not mine" 0 "" check share-keep //nas/theirs me
is "check: my share's access" 0 "" check share-access /mnt/media everyone
is "check: my share's removal" 0 "" check share-remove /mnt/media
is "check: a folder nothing is kept at" 65 "not a network share karchy keeps" check share-remove /mnt/nothing
is "check: a line karchy didn't write" 65 "not a network share karchy keeps" check share-access /mnt/hand everyone
is "check: a disk is not a share" 65 "not a network share karchy keeps" check share-access /mnt/data everyone
is "check: a share is not a disk" 65 "not a disk karchy keeps" check disk-access /mnt/media me
if grep -qx wheel < <(id -nG | tr ' ' '\n'); then
  is "check: an administrator changes someone else's share" 0 "" check share-access /mnt/theirs everyone
  is "check: an administrator changes a disk" 0 "" check disk-access /mnt/data me
else
  is "check: someone else's share" 65 "kept by someone else" check share-access /mnt/theirs everyone
  is "check: a disk, not an administrator" 65 "Only an administrator" check disk-access /mnt/data me
fi
if ((EUID != 0)); then
  is "a good request, not root" 77 "run as root" share-access /mnt/media everyone
fi
[[ $(sha256sum <"$KARCHY_KEPT_FSTAB") == "$(sha256sum <<FSTAB
UUID=aaaa / btrfs rw,noatime 0 0
//nas/media /mnt/media cifs credentials=/etc/karchy/smb/nas-media-1.cred,uid=$me,gid=$me,file_mode=0700,dir_mode=0700,iocharset=utf8,nofail,x-gvfs-show 0 0 # karchy-kept-mount
//nas/theirs /mnt/theirs cifs credentials=/etc/karchy/smb/nas-theirs-1.cred,uid=59998,gid=59998,file_mode=0700,dir_mode=0700,nofail 0 0 # karchy-kept-mount
//nas/by\040hand /mnt/hand cifs credentials=/root/x,uid=$me 0 0
UUID=bbbb /mnt/data ext4 nofail,x-gvfs-show,noatime 0 2 # karchy-data-disk
FSTAB
)" ]] && ok "nothing was written" || bad "the fstab copy changed"

exit "$fails"
