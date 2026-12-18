# Shared folders

A VM shares no host folder until one is added. A Linux guest gets each shared folder over 9p.

```bash
karchy vm share add <name> <folder> [--name <share>] [--read-only] [--at <guest path>]
karchy vm share set <name> <share> [--read-only|--read-write] [--at <guest path>|none]
karchy vm share remove <name> <share>
karchy vm share list <name> [--json]
```

- The share's name is its 9p mount tag: letters, digits, `.`, `_` and `-`, up to 31, unique in the VM. Without `--name` it is the folder's own name made safe, with `-2` added when taken.
- `--at` is where a karchy guest mounts it: a folder in `/mnt`, `/media` or `/srv`, or one inside a home (`/home/<person>/Projects`, not `/home/<person>` itself); without it, `/mnt/<share>`. Any other path is refused, by `karchy vm` and again by the guest, which also refuses a mount point reached through a link.
- A karchy guest mounts every shared folder at boot by itself, at the mount point given with `--at`, else `/mnt/<share>`; `journalctl -u 'karchy-vm-folder@*'` in the guest says what it mounted where. Any other Linux guest mounts each by hand: `share list --json` gives each folder's `mount_command`, for example `sudo mkdir -p /mnt/docs && sudo mount -t 9p -o trans=virtio,version=9p2000.L,ro docs /mnt/docs`.
- Files the guest writes there belong to the user on the host. `--read-only` keeps the guest from changing anything in it.
- `add`, `set` and `remove` need the VM stopped.
- In `vm.conf` each one is a line `folder=<share>|<rw|ro>|<guest path or empty>|<host folder>`.
