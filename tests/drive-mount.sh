#!/bin/bash
# karchy drive mount and karchy drive unmount on a made-up computer: which
# volume a device, a whole disk or a folder names, what the list offers, and
# which of Settings › Storage's own actions (karchy-settings-storage mount,
# unmount, unlock) each ends in. The volumes are the real
# karchy-settings-storage status reading a stand-in lsblk and fstab; the
# actions, udisksctl, findmnt and gum are stand-ins that write down what
# they were asked. Nothing here touches a disk.
# Usage: tests/drive-mount.sh [repo root]
set -uo pipefail
root=$(realpath "${1:-.}")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
pass=0 failures=0
check() { if [[ $2 == "$3" ]]; then pass=$((pass + 1)); else failures=$((failures + 1)); printf 'FAIL: %s:\n--- got\n%s\n--- want\n%s\n' "$1" "$2" "$3"; fi; }

mkdir -p "$tmp/bin" "$tmp/home" "$tmp/health" "$tmp/btrfs" "$tmp/media/PHOTOS" "$tmp/media/elsewhere"
photos=$tmp/media/PHOTOS

# The computer: the system on an encrypted NVMe disk; an internal disk with
# one volume that is not mounted; a USB stick with one volume mounted and one
# not; a locked encrypted stick; an unlocked and mounted one; a volume
# mounted at two folders; and an encrypted data disk karchy keeps mounted.
cat >"$tmp/lsblk.json" <<EOF
{"blockdevices": [
  {"name":"nvme0n1","path":"/dev/nvme0n1","type":"disk","size":1000204886016,"model":"Fast NVMe","serial":"A","tran":"nvme","rota":false,"rm":false,"hotplug":false,"fstype":null,"label":null,"uuid":null,"parttype":null,"mountpoints":[null],"fssize":null,"fsused":null,"fsavail":null,"children":[
    {"name":"nvme0n1p1","path":"/dev/nvme0n1p1","type":"part","size":2147483648,"fstype":"vfat","label":"EFI","uuid":"AAAA-0001","parttype":"c12a7328-f81f-11d2-ba4b-00a0c93ec93b","mountpoints":["/boot"],"fssize":2147483648,"fsused":1,"fsavail":2},
    {"name":"nvme0n1p2","path":"/dev/nvme0n1p2","type":"part","size":998000000000,"fstype":"crypto_LUKS","label":null,"uuid":"luks-root","parttype":"x","mountpoints":[null],"children":[
      {"name":"root","path":"/dev/mapper/root","type":"crypt","size":998000000000,"fstype":"btrfs","label":"karchy","uuid":"root-fs","parttype":null,"mountpoints":["/home","/"],"fssize":1,"fsused":1,"fsavail":1}]}]},
  {"name":"sda","path":"/dev/sda","type":"disk","size":500107862016,"model":"WD Blue ","serial":"B","tran":"sata","rota":true,"rm":false,"hotplug":false,"fstype":null,"label":null,"uuid":null,"parttype":null,"mountpoints":[null],"children":[
    {"name":"sda1","path":"/dev/sda1","type":"part","size":500000000000,"fstype":"ext4","label":"archive","uuid":"sda1-fs","parttype":"x","mountpoints":[null],"fssize":null,"fsused":null,"fsavail":null}]},
  {"name":"sdb","path":"/dev/sdb","type":"disk","size":32010928128,"model":"SanDisk Ultra","serial":"C","tran":"usb","rota":false,"rm":true,"hotplug":true,"fstype":null,"label":null,"uuid":null,"parttype":null,"mountpoints":[null],"children":[
    {"name":"sdb1","path":"/dev/sdb1","type":"part","size":16000000000,"fstype":"exfat","label":"PHOTOS","uuid":"sdb1-fs","parttype":"x","mountpoints":["$photos"],"fssize":1,"fsused":1,"fsavail":1},
    {"name":"sdb2","path":"/dev/sdb2","type":"part","size":16000000000,"fstype":"ext4","label":"work","uuid":"sdb2-fs","parttype":"x","mountpoints":[null],"fssize":null,"fsused":null,"fsavail":null}]},
  {"name":"sdc","path":"/dev/sdc","type":"disk","size":64000000000,"model":"Kingston","serial":"D","tran":"usb","rota":false,"rm":true,"hotplug":true,"fstype":null,"label":null,"uuid":null,"parttype":null,"mountpoints":[null],"children":[
    {"name":"sdc1","path":"/dev/sdc1","type":"part","size":64000000000,"fstype":"crypto_LUKS","label":null,"uuid":"sdc1-luks","parttype":"x","mountpoints":[null]}]},
  {"name":"sdd","path":"/dev/sdd","type":"disk","size":64000000000,"model":"Kingston","serial":"E","tran":"usb","rota":false,"rm":true,"hotplug":true,"fstype":null,"label":null,"uuid":null,"parttype":null,"mountpoints":[null],"children":[
    {"name":"sdd1","path":"/dev/sdd1","type":"part","size":64000000000,"fstype":"crypto_LUKS","label":null,"uuid":"sdd1-luks","parttype":"x","mountpoints":[null],"children":[
      {"name":"luks-secret","path":"/dev/mapper/luks-secret","type":"crypt","size":64000000000,"fstype":"ext4","label":"secret","uuid":"secret-fs","parttype":null,"mountpoints":["/run/media/you/secret"],"fssize":1,"fsused":1,"fsavail":1}]}]},
  {"name":"sde","path":"/dev/sde","type":"disk","size":250000000000,"model":"Old SSD","serial":"F","tran":"sata","rota":false,"rm":false,"hotplug":false,"fstype":null,"label":null,"uuid":null,"parttype":null,"mountpoints":[null],"children":[
    {"name":"sde1","path":"/dev/sde1","type":"part","size":250000000000,"fstype":"btrfs","label":"twice","uuid":"sde1-fs","parttype":"x","mountpoints":["/mnt/a","/mnt/twice"],"fssize":1,"fsused":1,"fsavail":1}]},
  {"name":"sdf","path":"/dev/sdf","type":"disk","size":2000000000000,"model":"Big Disk","serial":"G","tran":"sata","rota":true,"rm":false,"hotplug":false,"fstype":null,"label":null,"uuid":null,"parttype":null,"mountpoints":[null],"children":[
    {"name":"sdf1","path":"/dev/sdf1","type":"part","size":2000000000000,"fstype":"crypto_LUKS","label":null,"uuid":"sdf1-luks","parttype":"x","mountpoints":[null],"children":[
      {"name":"luks-data","path":"/dev/mapper/luks-data","type":"crypt","size":2000000000000,"fstype":"btrfs","label":"data","uuid":"data-fs","parttype":null,"mountpoints":["/mnt/data"],"fssize":1,"fsused":1,"fsavail":1}]}]}
]}
EOF
echo "UUID=data-fs /mnt/data btrfs noatime,nofail 0 0 # karchy-data-disk" >"$tmp/fstab"

stand_in() {
  cat >"$tmp/bin/$1"
  chmod +x "$tmp/bin/$1"
}
stand_in lsblk <<EOF
#!/bin/bash
[[ " \$* " == *" -J "* ]] && cat "$tmp/lsblk.json"
exit 0
EOF
# The page's command: its reading is the real one, its actions are noted.
stand_in karchy-settings-storage <<EOF
#!/bin/bash
[[ \$1 == status ]] && exec "$root/bin/karchy-settings-storage" status
echo "storage \$*" >>"$tmp/calls"
[[ ! -e $tmp/fail-storage ]]
EOF
stand_in udisksctl <<EOF
#!/bin/bash
echo "udisksctl \$*" >>"$tmp/calls"
if [[ -e $tmp/fail-udisks ]]; then
  echo "Error locking \$3: GDBus.Error:org.freedesktop.UDisks2.Error.DeviceBusy: The device is busy" >&2
  exit 1
fi
EOF
stand_in findmnt <<EOF
#!/bin/bash
echo "/run/media/you/\${*: -1}"
EOF
# gum choose: writes down the question and the list, picks the line of the
# list whose number is in $tmp/pick, and leaves as Esc does when there is
# none.
stand_in gum <<EOF
#!/bin/bash
printf '%s\n' "\$*" >"$tmp/question"
cat >"$tmp/asked"
[[ -e $tmp/pick ]] || exit 1
sed -n "\$(<"$tmp/pick")p" "$tmp/asked" | grep .
EOF
stand_in karchy-disk-fstab <<<'#!/bin/bash'

# Nothing here may reach the desktop or a real disk.
unset WAYLAND_DISPLAY HYPRLAND_INSTANCE_SIGNATURE DISPLAY
export KARCHY_PATH=$root HOME=$tmp/home PATH=$tmp/bin:$root/bin:$PATH LC_ALL=C.UTF-8
export KARCHY_FSTAB=$tmp/fstab KARCHY_DISK_HEALTH_DIR=$tmp/health KARCHY_BTRFS_SYSFS=$tmp/btrfs

# ran <name> <want: output, "exit N", then the calls> <command...>
ran() {
  local name=$1 want=$2 out code=0
  shift 2
  : >"$tmp/calls"
  out=$("$@" 2>&1) || code=$?
  check "$name" "$out
exit $code
$(<"$tmp/calls")" "$want"
}

# ------------------------------------------------------------------ mount
ran "mount: a volume by its name" "/dev/sda1 is mounted at /run/media/you//dev/sda1.
exit 0
storage mount /dev/sda1" karchy-drive-mount sda1
ran "mount: a whole disk is its one volume that is not mounted" "/dev/sdb2 is mounted at /run/media/you//dev/sdb2.
exit 0
storage mount /dev/sdb2" karchy-drive-mount /dev/sdb
ran "mount: a mounted volume says where it is" "/dev/sdb1 is already mounted at $photos.
exit 0
" karchy-drive-mount /dev/sdb1
ran "mount: the system's volume is mounted already" "/dev/nvme0n1p2 is already mounted at /.
exit 0
" karchy-drive-mount nvme0n1p2
ran "mount: a locked volume is unlocked, which mounts it" "
exit 0
storage unlock /dev/sdc1" karchy-drive-mount sdc1
ran "mount: a disk whose volume is locked" "
exit 0
storage unlock /dev/sdc1" karchy-drive-mount /dev/sdc
ran "mount: a disk with nothing left to mount" "Nothing to mount: every volume of /dev/sdd is mounted already.
exit 1
" karchy-drive-mount sdd
ran "mount: a name that is no drive" "sdz9 is not a drive or a volume. karchy drive mount lists the ones that can be mounted.
exit 1
" karchy-drive-mount sdz9
ran "mount: a folder is not taken" "$photos is not a drive or a volume. karchy drive mount lists the ones that can be mounted.
exit 1
" karchy-drive-mount "$photos"
touch "$tmp/fail-storage"
ran "mount: a mount that failed says nothing more" "
exit 1
storage mount /dev/sda1" karchy-drive-mount sda1
rm "$tmp/fail-storage"
ran "mount: two devices" "Usage: karchy-drive-mount [device]
exit 2
" karchy-drive-mount sda1 sdb2
ran "mount: an option" "Usage: karchy-drive-mount [device]
exit 2
" karchy-drive-mount --force

echo 2 >"$tmp/pick"
ran "mount: chosen from the list" "/dev/sdb2 is mounted at /run/media/you//dev/sdb2.
exit 0
storage mount /dev/sdb2" karchy-drive-mount
check "mount: the list is every volume that is not mounted, the system's left out" "$(head -n 1 "$tmp/question"; cat "$tmp/asked")" "choose --header Mount which drive?
/dev/sda1  archive  ext4  500 GB  (WD Blue)
/dev/sdb2  work  ext4  16 GB  (SanDisk Ultra)
/dev/sdc1  encrypted  64 GB  (Kingston)"
rm "$tmp/pick"
ran "mount: Esc at the list changes nothing" "
exit 130
" karchy-drive-mount

# ---------------------------------------------------------------- unmount
ran "unmount: a volume by its name" "/dev/sdb1 is unmounted.
exit 0
storage unmount /dev/sdb1" karchy-drive-unmount sdb1
ran "unmount: the folder it is mounted at" "/dev/sdb1 is unmounted.
exit 0
storage unmount /dev/sdb1" karchy-drive-unmount "$photos/"
ran "unmount: a whole disk is its one mounted volume" "/dev/sdb1 is unmounted.
exit 0
storage unmount /dev/sdb1" karchy-drive-unmount /dev/sdb
ran "unmount: an encrypted volume is locked afterwards" "/dev/mapper/luks-secret is unmounted and locked.
exit 0
storage unmount /dev/mapper/luks-secret
udisksctl lock -b /dev/sdd1" karchy-drive-unmount sdd1
ran "unmount: named by its opened volume, it is locked too" "/dev/mapper/luks-secret is unmounted and locked.
exit 0
storage unmount /dev/mapper/luks-secret
udisksctl lock -b /dev/sdd1" karchy-drive-unmount /dev/mapper/luks-secret
touch "$tmp/fail-udisks"
ran "unmount: a lock that failed says so in udisks' words" "The device is busy
/dev/mapper/luks-secret is unmounted but still unlocked.
exit 1
storage unmount /dev/mapper/luks-secret
udisksctl lock -b /dev/sdd1" karchy-drive-unmount sdd1
rm "$tmp/fail-udisks"
ran "unmount: an encrypted disk karchy keeps mounted stays unlocked" "/dev/mapper/luks-data is unmounted.
exit 0
storage unmount /dev/mapper/luks-data" karchy-drive-unmount sdf1
ran "unmount: the system's volume is refused" "/dev/nvme0n1p2 is part of the system and stays mounted.
exit 1
" karchy-drive-unmount nvme0n1p2
ran "unmount: / is refused" "/dev/mapper/root is part of the system and stays mounted.
exit 1
" karchy-drive-unmount /
ran "unmount: /boot is refused" "/dev/nvme0n1p1 is part of the system and stays mounted.
exit 1
" karchy-drive-unmount nvme0n1p1
ran "unmount: the system's disk has nothing to unmount" "/dev/nvme0n1 is not mounted.
exit 1
" karchy-drive-unmount nvme0n1
ran "unmount: a volume that is not mounted" "/dev/sda1 is not mounted.
exit 1
" karchy-drive-unmount sda1
ran "unmount: a locked volume is not mounted" "/dev/sdc1 is not mounted.
exit 1
" karchy-drive-unmount sdc1
ran "unmount: a volume mounted at two folders is left" "/dev/sde1 is mounted at several folders (/mnt/a, /mnt/twice) and stays mounted. Unmount each folder with umount.
exit 1
" karchy-drive-unmount sde1
ran "unmount: a folder no drive is mounted at" "No drive is mounted at $tmp/media/elsewhere.
exit 1
" karchy-drive-unmount "$tmp/media/elsewhere"
touch "$tmp/fail-storage"
ran "unmount: an unmount that failed locks nothing" "
exit 1
storage unmount /dev/mapper/luks-secret" karchy-drive-unmount sdd1
rm "$tmp/fail-storage"
ran "unmount: two devices" "Usage: karchy-drive-unmount [device | folder]
exit 2
" karchy-drive-unmount sdb1 sdd1

echo 1 >"$tmp/pick"
ran "unmount: chosen from the list" "/dev/sdb1 is unmounted.
exit 0
storage unmount /dev/sdb1" karchy-drive-unmount
check "unmount: the list is every mounted volume but the system's, with its folder" "$(head -n 1 "$tmp/question"; cat "$tmp/asked")" "choose --header Unmount which drive?
/dev/sdb1  PHOTOS  exfat  16 GB  $photos  (SanDisk Ultra)
/dev/mapper/luks-secret  secret  ext4  64 GB  /run/media/you/secret  (Kingston)
/dev/sde1  twice  btrfs  250 GB  /mnt/a  (Old SSD)
/dev/mapper/luks-data  data  btrfs  2 TB  /mnt/data  (Big Disk)"
rm "$tmp/pick"
ran "unmount: Esc at the list changes nothing" "
exit 130
" karchy-drive-unmount

# ------------------------------------------------------------ the routes
ran "karchy drive mount is the command" "/dev/sda1 is mounted at /run/media/you//dev/sda1.
exit 0
storage mount /dev/sda1" "$root/bin/karchy" drive mount sda1
ran "karchy drive unmount is the command" "/dev/sdb1 is unmounted.
exit 0
storage unmount /dev/sdb1" "$root/bin/karchy" drive unmount sdb1
check "karchy drive lists both" "$("$root/bin/karchy" drive | grep -c -e 'karchy drive mount \[device\]' -e 'karchy drive unmount \[device | folder\]')" 2

echo "drive-mount: $pass passed, $failures failed"
((failures == 0))
