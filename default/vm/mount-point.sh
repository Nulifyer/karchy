# shellcheck shell=bash
# Where a karchy guest may mount a folder its VM host shares (D-335): one
# rule for `karchy vm share --at` on the host (bin/karchy-vm, from
# /usr/share/karchy/default/vm) and for the guest's root helper that mounts
# it at boot (/usr/lib/karchy-vm/mount-folder, a copy in the karchy-vm
# package). Sourced, never run.
#
# A mount point is a folder for files, never one of the system's: under
# /mnt, /media or /srv (/mnt/<name> is the default), or a folder inside a
# home (/home/<person>/<folder>), not /home or a home itself. Absolute,
# printable, without '//', '.', '..', a trailing '/' or a '|', 4096 bytes at
# most. Anything else would let a share hide part of the guest, such as its
# package database under /var/lib.

vm_mount_point_ok() {
  local at=$1
  ((${#at} <= 4096)) || return 1
  [[ $at =~ ^/[[:print:]]+$ && $at != *'|'* && $at != *//* && $at != */ ]] || return 1
  [[ /$at/ != */../* && /$at/ != */./* ]] || return 1
  [[ $at =~ ^/(mnt|media|srv)/[^/]+(/[^/]+)*$ || $at =~ ^/home/[^/]+/[^/]+(/[^/]+)*$ ]]
}

# karchy-vm says the rule in the person's language: vms.notMountPoint in
# default/i18n/en/cli.json, which changes with it.
# shellcheck disable=SC2034 # read by the scripts that source this file
VM_MOUNT_POINT_RULE="a mount point is a folder in /mnt, /media or /srv, or one inside a home (/home/<person>/<folder>)"
