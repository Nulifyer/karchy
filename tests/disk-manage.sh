#!/bin/bash
# /usr/lib/karchy/disk-manage on real (virtual) disks: every change it makes,
# and what it refuses. It ERASES disks, so it runs only as root in a virtual
# machine, and only on disks whose serials are SPAREA, SPAREB (internal) and
# STICK (removable). Each needs 24 GB (the volumes it makes take 16 GB of
# SPAREA); tests/disk-manage.sh in the guest, with the checkout shared at
# /mnt/karchy:
#
#   tools/vm --name <vm> exec '/mnt/karchy/tests/disk-manage.sh <person>'
#
# The person (uid 1000 by default) is who the volumes are made for.
set -uo pipefail

person=${1:-$(id -nu 1000)}
uid=$(id -u "$person")
helper=/usr/lib/karchy/disk-manage
fails=0 count=0

(( EUID == 0 )) || { echo "run as root in a test VM" >&2; exit 1; }
[[ $(systemd-detect-virt) == kvm || $(systemd-detect-virt) == qemu ]] || { echo "only in a virtual machine" >&2; exit 1; }
disk() { lsblk -dnpo NAME,SERIAL | awk -v s="$1" '$2 == s { print $1 }'; }
A=$(disk SPAREA) B=$(disk SPAREB) S=$(disk STICK)
[[ -b $A && -b $B && -b $S ]] || { echo "the spare disks SPAREA, SPAREB and STICK are not here" >&2; exit 1; }

ok() { count=$((count + 1)); echo "ok   $1"; }
bad() { count=$((count + 1)); fails=$((fails + 1)); echo "FAIL $1"; }
is() { if [[ $2 == "$3" ]]; then ok "$1"; else bad "$1: wanted [$3], got [$2]"; fi; }
has() { if [[ $2 == *"$3"* ]]; then ok "$1"; else bad "$1: no [$3] in [$2]"; fi; }
said="" code=0
# As Settings runs it: root through pkexec for an internal disk, the person for a removable one.
as_root() { code=0; said=$(PKEXEC_UID=$uid "$helper" "$@" 2>&1 </dev/stdin) || code=$?; }
as_person() {
  code=0
  # A shell of the person's own desktop session, as polkit counts sessions.
  said=$(runuser -u "$person" -- env XDG_RUNTIME_DIR="/run/user/$uid" DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$uid/bus" \
    systemd-run --user --quiet --wait --pipe --collect "$helper" "$@" 2>&1 </dev/stdin) || code=$?
}
done_ok() { if (( code == 0 )); then ok "$1"; else bad "$1: exit $code, $said"; fi; }
refused() { if (( code == 1 )) && [[ $said == "$2"$'\t'* ]]; then ok "$1"; else bad "$1: wanted $2, got exit $code, $said"; fi; }
fs() { udevadm settle; lsblk -dnro FSTYPE,LABEL "$1" | tr ' ' ':'; }
size() { lsblk -dnbo SIZE "$1"; }
where() { findmnt -nro TARGET --source "$1" | head -n 1; }
free() { "$helper" list | jq -r --arg d "$1" '.[] | select(.path == $d).parts | map(select(.kind == "free")) | .[0] | "\(.offset) \(.size)"'; }
can() { "$helper" list | jq -r --arg v "$1" '.[].parts[] | select(.partition == $v).can | join(" ")'; }
fstab() { grep -c "$1.*# karchy-data-disk\$" /etc/fstab; }
G=$((1 << 30))

umount -q "$A"?* "$B"?* "$S"?* 2>/dev/null
for d in "$A" "$B" "$S"; do wipefs -qaf "$d"?* "$d" 2>/dev/null; done
sed -i '/# karchy-data-disk$/d' /etc/fstab
systemctl daemon-reload
udevadm settle
cp /etc/fstab /tmp/fstab.before
# A refusal has touched nothing: every line of the system's is still there.
awk '!/^#/ && $2 == "/"' /etc/fstab | grep . >/dev/null || { echo "this VM's /etc/fstab has no line for /: set it right first" >&2; exit 1; }
untouched() { cmp -s /etc/fstab /tmp/fstab.before && ok "fstab is untouched after $1" || bad "fstab after $1: $(diff /tmp/fstab.before /etc/fstab)"; }

echo "== what is refused"
system=$(findmnt -nro SOURCE / | sed 's/\[.*//')
system_part=$(lsblk -nrspo NAME,TYPE "$system" | awk '$2 == "part" { print $1; exit }')
system_disk=$(lsblk -nrspo NAME,TYPE "$system" | awk '$2 == "disk" { print $1; exit }')
boot=$(findmnt -nro SOURCE /boot)
is "the system has no changes" "$(can "$system_part")" ""
is "/boot has no changes" "$(can "$boot")" ""
for target in "$system" "$system_part" "$boot" "$system_disk"; do
  as_root format "$target" btrfs x; refused "format $target" inUse
  as_root delete "$target"; refused "delete $target" inUse
  as_root resize "$target" $G; refused "resize $target" inUse
done
as_root erase "$system_disk" btrfs x; refused "erase the system disk" inUse
untouched "the system's volumes and disk"
as_root format /dev/nothing btrfs x; refused "a disk that isn't there" gone
as_root format /etc/fstab btrfs x; is "a file" $code 64
as_root format "$A" zfs x; is "an unknown file system" $code 64
as_root create "$A" 0x10 $G btrfs x; is "an offset that is no number" $code 64
as_root erase "$A" fat32 "TWELVE CHARS"; refused "a long FAT name" nameLong
as_root erase "$A" exfat "a/b"; refused "a name with a slash" nameCharacters
as_root erase "$A" btrfs " "; refused "an empty name" name
as_root erase "$A" btrfs $'a\nb'; refused "a name with a line break" name

echo "== an empty internal disk"
is "it is all unallocated" "$(free "$A" | cut -d' ' -f1)" 1048576
read -r at room < <(free "$A")
as_root create "$A" "$at" $((6 * G)) btrfs "My Games"; done_ok "create btrfs"
is "its file system and name" "$(fs "${A}1")" 'btrfs:My\x20Games'
is "kept at its own folder" "$(where "${A}1")" /mnt/My-Games
is "a line in fstab" "$(fstab My-Games)" 1
runuser -u "$person" -- touch "/mnt/My-Games/mine" && ok "the person writes to it" || bad "the person can't write to it"
read -r at room < <(free "$A")
as_root create "$A" "$at" $((4 * G)) ext4 Work; done_ok "create ext4"
is "ext4 is kept" "$(where "${A}2")" /mnt/Work
read -r at room < <(free "$A")
as_root create "$A" "$at" $((3 * G)) ntfs Windows; done_ok "create NTFS"
is "NTFS" "$(fs "${A}3")" ntfs:Windows
read -r at room < <(free "$A")
as_root create "$A" "$at" $((3 * G)) fat32 camera; done_ok "create FAT32"
is "FAT32, in capitals" "$(fs "${A}4")" vfat:CAMERA
read -r at room < <(free "$A")
as_root create "$A" "$at" "$room" exfat Share; done_ok "create exFAT in what is left"
is "exFAT" "$(fs "${A}5")" exfat:Share
is "nothing is left" "$(free "$A")" "null null"
as_root create "$A" 1048576 $G btrfs x; refused "create where there is a volume" changed
is "exFAT's size stays" "$(can "${A}5")" "rename format delete"

echo "== rename"
as_root rename "${A}1" "Spiele, alt"; done_ok "btrfs while mounted"
is "the new name" "$(btrfs filesystem label /mnt/My-Games)" "Spiele, alt"
has "Files' name follows" "$(grep My-Games /etc/fstab)" "x-gvfs-name=Spiele%2C%20alt"
findmnt --verify >/dev/null 2>&1; mount -fa && ok "fstab still reads" || bad "fstab doesn't read"
as_root rename "${A}4" photos; done_ok "FAT, unmounted for it"
is "FAT's name" "$(fs "${A}4")" vfat:PHOTOS
[[ -n $(where "${A}4") ]] && ok "FAT is mounted again" || bad "FAT isn't mounted again"
as_root rename "${A}3" Fenster; done_ok "NTFS"
is "NTFS' name" "$(fs "${A}3")" ntfs:Fenster

echo "== resize"
for n in 1 2 3 4; do head -c 200M /dev/urandom >"$(where "${A}$n")/data.bin"; done
sync
declare -A sum; for n in 1 2 3 4; do sum[$n]=$(md5sum <"$(where "${A}$n")/data.bin"); done
for n in 1 2 3 4; do
  before=$(size "${A}$n")
  as_root resize "${A}$n" $((before - G)); done_ok "make ${A}$n smaller ($(fs "${A}$n"))"
  is "its size" "$(size "${A}$n")" $((before - G))
  is "its files" "$(md5sum <"$(where "${A}$n")/data.bin")" "${sum[$n]}"
  as_root resize "${A}$n" "$before"; done_ok "make ${A}$n larger"
  is "its size again" "$(size "${A}$n")" "$before"
  is "its files still" "$(md5sum <"$(where "${A}$n")/data.bin")" "${sum[$n]}"
  room=$(df -B1 --output=size "$(where "${A}$n")" | tail -n 1)
  (( room > before * 90 / 100 )) && ok "the file system fills it" || bad "the file system has $room of $before"
done
as_root resize "${A}1" $((100 << 20)); refused "smaller than its files" changed
as_root resize "${A}1" $((20 * G)); refused "larger than the room" changed
is "btrfs is whole" "$(btrfs scrub start -B /mnt/My-Games 2>&1 | grep -c 'no errors found')" 1

echo "== in use"
( cd /mnt/Work && exec sleep 600 ) & holder=$!
sleep 0.5
for change in "format ${A}2 btrfs x" "delete ${A}2" "erase $A btrfs x"; do
  # shellcheck disable=SC2086
  as_root $change; refused "$change" busy
done
is "nothing is lost" "$(md5sum </mnt/Work/data.bin)" "${sum[2]}"
is "still kept" "$(fstab /mnt/Work)" 1
kill $holder; wait $holder 2>/dev/null
for n in 1 2 3 4 5; do [[ -n $(where "${A}$n") ]] || mount "/dev/disk/by-uuid/$(lsblk -dno UUID "${A}$n")"; done

echo "== format and delete"
as_root format "${A}2" btrfs Work; done_ok "format a kept volume"
is "the new file system" "$(fs "${A}2")" btrfs:Work
is "in the same folder" "$(where "${A}2")" /mnt/Work
is "one line for it" "$(fstab /mnt/Work)" 1
echo "UUID=$(lsblk -dno UUID "${A}3") /srv/x ntfs3 noauto 0 0" >>/etc/fstab
as_root format "${A}3" btrfs x; refused "a volume another line names" byHand
as_root erase "$A" btrfs x; refused "a disk with one" byHand
sed -i '\|/srv/x|d' /etc/fstab
as_root delete "${A}2"; done_ok "delete a kept volume"
[[ ! -e /mnt/Work && $(fstab /mnt/Work) == 0 && ! -b ${A}2 ]] && ok "its line, folder and partition are gone" || bad "something of it is left"
systemctl is-enabled btrfs-scrub@mnt-Work.timer >/dev/null 2>&1 && bad "its monthly check is left" || ok "its monthly check is gone"

echo "== encrypted"
as_root erase "$B" btrfs Geheim encrypt <<<'päss wörd 1'; done_ok "erase, encrypted"
clear=$(lsblk -nrpo NAME,TYPE "$B" | awk '$2 == "crypt" { print $1 }')
is "the volume in it" "$(fs "$clear")" btrfs:Geheim
has "mounted for the person" "$(where "$clear")" "/run/media/$person/Geheim"
runuser -u "$person" -- touch "$(where "$clear")/mine" && ok "they write to it" || bad "they can't write to it"
printf 'päss wörd 1' | cryptsetup open --test-passphrase "${B}1" - && ok "the password opens it" || bad "the password doesn't open it"
is "sizes asks for the password" "$(PKEXEC_UID=$uid "$helper" sizes "$clear" | jq .password)" true
before=$(size "${B}1")
as_root resize "$clear" $((before - 2 * G)) password <<<'wrong one'
(( code == 1 )) && ok "a wrong password ($said)" || bad "a wrong password: exit $code"
as_root resize "$clear" $((before - 4 * G)) password <<<'päss wörd 1'; done_ok "make it smaller"
is "the partition" "$(size "${B}1")" $((before - 4 * G))
as_root resize "$clear" $((before - 2 * G)) password <<<'päss wörd 1'; done_ok "make it larger"
is "the partition again" "$(size "${B}1")" $((before - 2 * G))
grep -q 'no errors found' < <(btrfs scrub start -B "$(where "$clear")" 2>&1) && ok "it is whole" || bad "it has errors"
udisksctl unmount -b "$clear" >/dev/null; udisksctl lock -b "${B}1" >/dev/null
is "locked: format and delete" "$(can "${B}1")" "format delete"
as_root format "${B}1" ext4 Plain; done_ok "format a locked volume"
is "plain now" "$(fs "${B}1")" ext4:Plain

echo "== an installer's encrypted data disk (a key and crypttab)"
umount "$(where "${B}1")"; sed -i '/# karchy-data-disk$/d' /etc/fstab
head -c 64 /dev/urandom >/etc/cryptsetup-keys.d/spare.key 2>/dev/null || { install -d -m 700 /etc/cryptsetup-keys.d; head -c 64 /dev/urandom >/etc/cryptsetup-keys.d/spare.key; }
cryptsetup luksFormat -q --key-file /etc/cryptsetup-keys.d/spare.key "${B}1"
cp /etc/crypttab /tmp/crypttab.before 2>/dev/null || : >/tmp/crypttab.before
echo "spare UUID=$(blkid -s UUID -o value "${B}1") /etc/cryptsetup-keys.d/spare.key luks,nofail" >>/etc/crypttab
cryptsetup open --key-file /etc/cryptsetup-keys.d/spare.key "${B}1" spare
mkfs.btrfs -q -L Daten /dev/mapper/spare; udevadm settle; sleep 1
karchy-disk-fstab line /dev/mapper/spare "$uid" "$uid" >>/etc/fstab; systemctl daemon-reload; mkdir -p /mnt/Daten; mount /mnt/Daten
is "its password isn't asked for" "$(PKEXEC_UID=$uid "$helper" sizes /dev/mapper/spare | jq .password)" false
before=$(size "${B}1")
as_root resize /dev/mapper/spare $((before - G)); done_ok "resize it with its key"
as_root delete /dev/mapper/spare; done_ok "delete it"
cmp -s /etc/crypttab /tmp/crypttab.before && ok "crypttab is as before" || bad "crypttab: $(diff /tmp/crypttab.before /etc/crypttab)"
[[ ! -e /etc/cryptsetup-keys.d/spare.key ]] && ok "its key is gone" || bad "its key is left"
is "its fstab line is gone" "$(fstab Daten)" 0

echo "== the older partition table"
table() { umount -q "$B"?*; wipefs -qaf "$B"?* "$B" 2>/dev/null; sed -i '/# karchy-data-disk$/d' /etc/fstab; systemctl daemon-reload; printf "$1" | sfdisk -q --wipe always --wipe-partitions always "$B"; udevadm settle; sleep 1; }
table 'label: dos\n,2G,7\n,2G,7\n,2G,7\n'
for name in Vier Fünf; do
  read -r at room < <(free "$B")
  as_root create "$B" "$at" $((2 * G)) ext4 "$name"; done_ok "a fourth and a fifth volume ($name)"
done
table 'label: dos\n,2G,7\n,2G,7\n,2G,7\n,2G,7\n'
is "four primary ones fill it" "$("$helper" list | jq -r --arg d "$B" '.[] | select(.path == $d).parts[] | select(.kind == "free").create')" false
read -r at room < <(free "$B")
as_root create "$B" "$at" $((2 * G)) ext4 x; refused "a fifth where they do" full
table 'label: dos\n,2G,7\n,,E\n,2G,7\n'
read -r at room < <(free "$B")
as_root create "$B" "$at" $((2 * G)) ext4 Logisch; done_ok "a volume in the extended partition"
is "a logical one" "$(fs "${B}6")" ext4:Logisch
for verb in "format ${B}2 btrfs x" "delete ${B}2" "format $B btrfs x" "delete $B"; do
  # shellcheck disable=SC2086
  as_root $verb; refused "$verb (around other volumes)" cannot
done
is "they are all there" "$(lsblk -nro TYPE "$B" | grep -c part)/$(fs "${B}6")" 4/ext4:Logisch
loop=$(losetup -f --show /etc/os-release); udevadm settle; sleep 1
as_root format "$loop" btrfs x; refused "a loop device" cannot
losetup -d "$loop"

echo "== members of a group are left alone"
table 'label: gpt\n,4G\n,4G\n'
mkfs.btrfs -qf -L Pool "${B}1" "${B}2"; udevadm settle; sleep 1
is "a btrfs pool's first" "$(can "${B}1")" ""
is "a btrfs pool's second" "$(can "${B}2")" ""
as_root erase "$B" btrfs x; refused "erase a disk of a pool" inUse
wipefs -qaf "${B}1" "${B}2"; mkswap -q "${B}1"; swapon "${B}1"; udevadm settle; sleep 1
is "swap in use" "$(can "${B}1")" ""
swapoff "${B}1"; sleep 1
is "swap not in use" "$(can "${B}1")" "format delete"
as_root erase "$B" btrfs Sauber; done_ok "erase a disk with other things on it"
is "one volume" "$(lsblk -nro TYPE "$B" | grep -c part)" 1

echo "== a USB stick, as the person"
grep -qx no < <("$helper" admin "$S") && ok "no administrator is needed" || bad "an administrator is needed"
grep -qx yes < <("$helper" admin "$A") && ok "one is for an internal disk" || bad "none is for an internal disk"
as_person erase "$S" exfat PHOTOS; done_ok "erase the stick"
is "the older table, for cameras" "$(lsblk -dno PTTYPE "$S")" dos
is "exFAT" "$(fs "${S}1")" exfat:PHOTOS
has "mounted" "$(where "${S}1")" "/run/media/$person/PHOTOS"
as_person format "${S}1" ext4 Stick; done_ok "format it as ext4"
runuser -u "$person" -- touch "$(where "${S}1")/mine" && ok "the person writes to it" || bad "the person can't write to it"
as_person format "${S}1" btrfs Secret encrypt <<<'stick'; done_ok "format it encrypted"
clear=$(lsblk -nrpo NAME,TYPE "$S" | awk '$2 == "crypt" { print $1 }')
runuser -u "$person" -- touch "$(where "$clear")/mine" && ok "the person writes to that" || bad "the person can't write to that"
as_person rename "$clear" Other; done_ok "rename it"
as_person resize "$clear" $((4 * G)) password <<<'stick'; done_ok "make it smaller"
as_person delete "$clear"; done_ok "delete it"
read -r at room < <(free "$S")
as_person create "$S" "$at" $((2 * G)) fat32 boot; done_ok "create on it"
is "FAT32" "$(fs "${S}1")" vfat:BOOT

echo "== the end"
as_root erase "$A" btrfs Ende; done_ok "erase an internal disk with volumes on it"
is "kept" "$(where "${A}1")" /mnt/Ende
umount /mnt/Ende /mnt/Sauber; as_root delete "${A}1"; as_root delete "${B}1"
cmp -s /etc/fstab /tmp/fstab.before && ok "fstab is as it was" || bad "fstab: $(diff /tmp/fstab.before /etc/fstab)"
echo
echo "disk-manage: $((count - fails)) of $count passed"
(( fails == 0 ))
