#!/bin/bash

# The installer's disks as people know them (D-272), from a made-up lsblk
# (tests/installer-disks/lsblk.json): the picker's rows (model, decimal size,
# what is on the disk, the device last), what is never offered (the install
# stick, zram, loop, optical, read-only), twins told apart by serial, the
# other internal disks the form asks about, the volumes a kept disk mounts,
# and the summary's plan for each disk from the answers.

set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
export KARCHY_LSBLK_JSON=$root/tests/installer-disks/lsblk.json
export KARCHY_INSTALL_LOG=/dev/null
KARCHY_SRC=$root
# shellcheck source=install/lib.sh
source "$root/install/lib.sh"
# shellcheck source=install/disks.sh
source "$root/install/disks.sh"
# shellcheck source=install/form.sh
source "$root/install/form.sh"
# No live ISO here: nothing is mounted at /run/archiso/bootmnt.
findmnt() { return 1; }
failed=0

same() {
  local what="$1" want="$2" got="$3"
  if [[ $got == "$want" ]]; then
    echo "ok   $what"
  else
    echo "FAIL $what"
    diff <(echo "$want") <(echo "$got") | sed 's/^/     /'
    failed=1
  fi
}

same "the picker's rows" \
"Samsung SSD 970 EVO Plus 1TB     1 TB  Windows                         nvme0n1
Samsung SSD 990 PRO 2TB …111A    2 TB  empty                           nvme1n1
Samsung SSD 990 PRO 2TB …222B    2 TB  ext4 (Games)                    nvme2n1
Samsung SSD 860 EVO 4TB          4 TB  encrypted (data)                sda
WDC WD5000AAKX                 500 GB  karchy                          sdb
ST8000DM004                      8 TB  XFS (backup)                    sdc
Expansion HDD (USB)              1 TB  exFAT (Backup)                  sde
Virtual disk                    69 GB  empty                           vda
Virtual disk                   107 GB  ext4 (scratch)                  vdb
Flash storage                   64 GB  exFAT (CAMERA)                  mmcblk0
Many Parts                     256 GB  ext4 (home), btrfs (root), NT…  sdf" \
  "$(disks_picker_rows)"

same "a disk named in sentences" "Samsung SSD 860 EVO 4TB, 4 TB" "$(disks_title /dev/sda)"

same "the other internal disks: not the target, USB, hot-pluggable or the stick" \
"/dev/nvme0n1
/dev/nvme2n1
/dev/sda
/dev/sdb
/dev/vda
/dev/vdb
/dev/mmcblk0
/dev/sdf" "$(disks_others /dev/nvme1n1)"

same "an empty disk" "yes no" "$(disks_empty /dev/nvme1n1 && echo yes) $(disks_empty /dev/vdb || echo no)"
same "Windows is found by its reserved partitions" "yes no" \
  "$(disks_windows /dev/nvme0n1 && echo yes) $(disks_windows /dev/sdf || echo no)"

# disks_volumes separates its fields with 0x1f; shown here with "|".
volumes() { disks_volumes "$1" | tr '\037' '|'; }
same "a Windows disk mounts its system partition, not EFI or recovery" \
  "/dev/nvme0n1p3|ntfs||998000000000" "$(volumes /dev/nvme0n1)"
same "an encrypted disk offers its volume" "/dev/sda1|crypto_LUKS|data|4000785964544" "$(volumes /dev/sda)"
same "a disk formatted whole is its own volume" "/dev/vdb|ext4|scratch|107374182400" "$(volumes /dev/vdb)"
same "only filesystems karchy mounts" \
"/dev/sdf1|ext4|home|40000000000
/dev/sdf2|btrfs|root|40000000000
/dev/sdf3|ntfs|Media|40000000000
/dev/sdf4|exfat||40000000000" "$(volumes /dev/sdf)"

# The summary's plan, from the answers.
KARCHY_PASSWORD=x
KARCHY_DISK=/dev/nvme1n1
KARCHY_ENCRYPT=encrypted
KARCHY_ENCRYPT_DISKS="/dev/vda"
KARCHY_PLAIN_DISKS="/dev/nvme2n1"
KARCHY_DISK_NAMES=("/dev/vda=Projects" "/dev/nvme2n1=Steam Library" "/dev/sda1=Archive" "/dev/sdf3=Movies")
KARCHY_UNLOCK=([/dev/sda1]=secret)
same "what happens to each other disk" \
"/dev/nvme0n1	kept, shown as NTFS part
/dev/nvme2n1	erased, becomes Steam Library (not encrypted)
/dev/sda	kept, shown as Archive, opens at boot
/dev/sdb	kept, karchy stays locked
/dev/vda	erased, becomes Projects (encrypted)
/dev/vdb	kept, shown as scratch
/dev/mmcblk0	kept, shown as CAMERA
/dev/sdf	kept, shown as home; shown as root; shown as Movies; shown as exFAT part" "$(form_disk_plan)"
same "the other disks on the form's screen" "Projects (erased), Steam Library (erased), Archive, Movies" "$(form_other_disks_label)"
KARCHY_UNLOCK=()
same "an encrypted volume without its password stays locked" \
  "/dev/sda	kept, data stays locked" "$(form_disk_plan | grep '^/dev/sda	')"

# An answer file's kept encrypted volumes that the install password opens.
# cryptsetup stands in: the password x opens /dev/sda1 only. /dev/sdb2 needs
# another; /dev/vda is erased, so it isn't tried.
cryptsetup() { local key; key=$(cat); [[ $key == x && ${!#} == /dev/sda1 ]]; }
unlocked() { local p; for p in "${!KARCHY_UNLOCK[@]}"; do echo "$p=${KARCHY_UNLOCK[$p]}"; done; }
form_unlock_with_password
same "the install password opens a kept encrypted volume" "/dev/sda1=x" "$(unlocked)"
KARCHY_ENCRYPT=login
form_unlock_with_password
same "without an encrypted system disk none is opened" "" "$(unlocked)"
KARCHY_ENCRYPT=encrypted

KARCHY_DISK_NAMES=("/dev/x=data" "/dev/y=Data 2")
same "free names count up and ignore case" "Data 3" "$(form_free_name Data)"
same "a name in use is found whatever its case" "yes" "$(form_name_taken DATA && echo yes)"

# The account the form makes: its full name is judged by the same owner as
# the username (system/users), before anything is erased.
same "a full name is accepted" "" "$(form_user_refusal tester "Kim Tester")"
same "no full name is accepted" "" "$(form_user_refusal tester "")"
same "a full name with a colon is refused" "A full name can't contain : , or =, and is 80 characters at most." \
  "$(form_user_refusal tester "Kim: Tester")"

exit "$failed"
