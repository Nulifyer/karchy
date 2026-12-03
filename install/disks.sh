# shellcheck shell=bash
# The computer's disks as people know them: model, size and what is on each,
# for the installer's questions and its summary (D-272). Sourced by
# install/karchy-install; tests/installer-disks.sh reads it with a made-up
# lsblk (KARCHY_LSBLK_JSON, a file of `lsblk -J -b` output).
#
# Sizes are decimal, as disks are sold ("1 TB", "512 GB"), not lsblk's
# binary "931.5G". A disk without a model name is named by how it is
# attached. Two disks with the same model and size are told apart by the end
# of their serial numbers.

DISKS_LSBLK_COLUMNS=PATH,NAME,TYPE,TRAN,RM,HOTPLUG,RO,SIZE,MODEL,SERIAL,FSTYPE,LABEL,PARTTYPE,PARTLABEL,PKNAME

# Partition types that hold no files of their own: EFI system, Microsoft
# reserved, Windows recovery.
DISKS_EFI_TYPE=c12a7328-f81f-11d2-ba4b-00a0c93ec93b
DISKS_MSR_TYPE=e3c9e316-0b5c-4db8-817d-f92df00215ae
DISKS_RECOVERY_TYPE=de94bba4-06d1-4d40-a16a-bfd50179d6ac

disks_json() {
  if [[ -n ${KARCHY_LSBLK_JSON:-} ]]; then
    cat "$KARCHY_LSBLK_JSON"
  else
    lsblk -J -b -o "$DISKS_LSBLK_COLUMNS"
  fi
}

# The disk the installer booted from: the one /run/archiso/bootmnt is on, or
# any disk that holds an ISO image (a copy-to-RAM boot has no bootmnt).
disks_install_media() {
  local part
  part=$(findmnt -no SOURCE /run/archiso/bootmnt 2>/dev/null || true)
  [[ -z $part ]] || lsblk -npo PKNAME "$part" 2>/dev/null | head -n 1
  disks_json | jq -r '.blockdevices[] | select(.type == "disk")
    | select(.fstype == "iso9660" or any(.children[]?; .fstype == "iso9660")) | .path'
}

# One line per disk the installer may use, tab-separated:
#   path  kind  name  size  contents
# kind: internal, usb, or card (removable: an SD card or a card reader).
# Never the install media, a read-only disk, zram, loop or RAM disks.
disks_table() {
  local skip
  skip=$(disks_install_media | sort -u | paste -sd' ' -)
  disks_json | jq -r --arg skip " $skip " \
    --arg efi "$DISKS_EFI_TYPE" --arg msr "$DISKS_MSR_TYPE" --arg recovery "$DISKS_RECOVERY_TYPE" '
    def size_text:
      if . >= 1e12 then ((. / 1e11 | round) / 10 | tostring | sub("\\.0$"; "")) + " TB"
      elif . >= 1e9 then (. / 1e9 | round | tostring) + " GB"
      else (. / 1e6 | round | tostring) + " MB" end;
    def fs_name:
      {ntfs: "NTFS", exfat: "exFAT", vfat: "FAT", ext4: "ext4", ext3: "ext3", ext2: "ext2",
       btrfs: "btrfs", xfs: "XFS", crypto_LUKS: "encrypted", LVM2_member: "LVM",
       linux_raid_member: "RAID", zfs_member: "ZFS", iso9660: "install media",
       swap: "swap", bitlocker: "BitLocker"}[.] // .;
    def part_text:
      (.fstype | fs_name) + (if (.label // "") != "" then " (\(.label))" else "" end);
    def kind:
      if .tran == "usb" then "usb" elif .rm then "card" else "internal" end;
    def plain_name:
      (.model // "" | gsub("^\\s+|\\s+$"; "")) as $m
      | if $m != "" then $m
        elif .tran == "nvme" then "NVMe disk"
        elif .tran == "sata" or .tran == "ata" then "SATA disk"
        elif .tran == "usb" then "USB disk"
        elif (.name | test("^vd")) then "Virtual disk"
        elif (.name | startswith("mmcblk")) then "Flash storage"
        else "Disk" end;
    def contents:
      (.children // []) as $parts
      | if (.fstype // "") != "" then [part_text]
        elif ($parts | length) == 0 then ["empty"]
        else
          ($parts | any(.parttype == $msr or .parttype == $recovery or .fstype == "bitlocker")) as $windows
          | ($parts | any((.partlabel // "") == "karchy" or (.label // "") == "karchy")) as $karchy
          | [ (if $windows then "Windows" else empty end),
              (if $karchy then "karchy" else empty end),
              ($parts[]
                | select(.parttype != $efi and .parttype != $msr and .parttype != $recovery)
                | select(.fstype != "swap")
                | select(($windows and (.fstype == "ntfs" or .fstype == "bitlocker") and (.label // "") == "") | not)
                | select(($karchy and ((.partlabel // "") == "karchy" or (.label // "") == "karchy")) | not)
                | if (.fstype // "") == "" then "unknown partition" else part_text end) ]
          | if length == 0 then ["no files"] else . end
        end
      | if length > 3 then .[:3] + ["\(length - 3) more"] else . end
      | join(", ");
    [.blockdevices[]
      | select(.type == "disk" and (.ro | not))
      | select(.path | test("^/dev/(zram|loop|ram|sr)") | not)
      | select(.path as $p | $skip | contains(" \($p) ") | not)] as $disks
    | $disks[]
    | . as $d
    | ($disks | map(select(plain_name == ($d | plain_name) and .size == $d.size)) | length) as $twins
    | [.path, kind,
       (plain_name + (if $twins > 1 and (.serial // "") != "" then " …" + (.serial | .[-4:]) else "" end)),
       (.size | size_text), contents]
    | @tsv'
}

# One field of a disk's line in disks_table: disks_field <path> <name|size|contents|kind>.
disks_field() {
  local column
  case "$2" in
    kind) column=2 ;;
    name) column=3 ;;
    size) column=4 ;;
    contents) column=5 ;;
  esac
  disks_table | awk -F'\t' -v p="$1" -v c="$column" '$1 == p { print $c }'
}

# "Samsung SSD 970 EVO Plus 1TB, 1 TB": how a disk is named in sentences.
disks_title() {
  local name size
  IFS=$'\t' read -r _ _ name size _ < <(disks_table | awk -F'\t' -v p="$1" '$1 == p')
  echo "${name:-$1}, ${size:-?}"
}

# The other internal disks: every disk that isn't the target, the install
# media, removable or hot-pluggable (the disks karchy-disk-fstab mounts, D-24).
disks_others() {
  local target="$1"
  disks_json | jq -r --arg target "$target" --arg skip " $(disks_install_media | sort -u | paste -sd' ' -) " '
    .blockdevices[]
    | select(.type == "disk" and (.ro | not) and (.rm | not) and (.hotplug | not))
    | select(.tran != "usb")
    | select(.path | test("^/dev/(zram|loop|ram|sr)") | not)
    | select(.path as $p | $p != $target and ($skip | contains(" \($p) ") | not))
    | .path'
}

# Whether a disk holds nothing: no partitions and no filesystem.
disks_empty() {
  disks_json | jq -e --arg p "$1" '.blockdevices[] | select(.path == $p)
    | ((.children // []) | length) == 0 and (.fstype // "") == ""' >/dev/null
}

# What karchy can mount from a kept disk, one per line, fields separated by
# the unit separator (0x1f; a tab would merge an empty label away):
#   path  fstype  label  size
# The disk itself when it has no partitions, otherwise its partitions, by the
# rule karchy-disk-fstab mounts by: a filesystem it knows or an encrypted
# volume, at least 1 GiB, not EFI or Windows recovery.
disks_volumes() {
  disks_json | jq -r --arg p "$1" --arg efi "$DISKS_EFI_TYPE" --arg recovery "$DISKS_RECOVERY_TYPE" '
    .blockdevices[] | select(.path == $p)
    | (if (.fstype // "") != "" then [.] else (.children // []) end)[]
    | select(.fstype as $f | ["ntfs", "exfat", "vfat", "ext4", "btrfs", "xfs", "crypto_LUKS"] | index($f))
    | select(.parttype != $efi and .parttype != $recovery)
    | select(.size >= 1073741824)
    | [.path, .fstype, (.label // ""), (.size | tostring)] | join("\u001f")'
}

# Whether the disk holds Windows (a Microsoft reserved or recovery partition).
disks_windows() {
  disks_json | jq -e --arg p "$1" --arg msr "$DISKS_MSR_TYPE" --arg recovery "$DISKS_RECOVERY_TYPE" '
    .blockdevices[] | select(.path == $p)
    | any(.children[]?; .parttype == $msr or .parttype == $recovery)' >/dev/null
}

# The rows of the disk picker: name, size and contents in aligned columns,
# the device name last. One row per line of disks_table, in its order.
disks_picker_rows() {
  local -a paths names sizes contents kinds
  local path kind name size what i wname=4 wsize=4 wwhat=8
  while IFS=$'\t' read -r path kind name size what; do
    case "$kind" in
      usb) name+=" (USB)" ;;
      card) name+=" (SD card)" ;;
    esac
    paths+=("$path") kinds+=("$kind") names+=("$name") sizes+=("$size") contents+=("$what")
    ((${#name} > wname)) && wname=${#name}
    ((${#size} > wsize)) && wsize=${#size}
    ((${#what} > wwhat)) && wwhat=${#what}
  done < <(disks_table)
  ((wname > 32)) && wname=32
  ((wwhat > 30)) && wwhat=30
  for i in "${!paths[@]}"; do
    name=${names[i]}
    ((${#name} <= wname)) || name="${name:0:wname-1}…"
    what=${contents[i]}
    ((${#what} <= wwhat)) || what="${what:0:wwhat-1}…"
    printf '%-*s  %*s  %-*s  %s\n' "$wname" "$name" "$wsize" "${sizes[i]}" "$wwhat" "$what" "${paths[i]#/dev/}"
  done
}

# A filesystem type as people read it: "NTFS", "exFAT", "ext4".
disks_fs_name() {
  case "$1" in
    ntfs) echo NTFS ;;
    exfat) echo exFAT ;;
    vfat) echo FAT ;;
    xfs) echo XFS ;;
    crypto_LUKS) echo encrypted ;;
    *) echo "$1" ;;
  esac
}
