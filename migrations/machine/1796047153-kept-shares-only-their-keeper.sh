# A kept network share is its keeper's alone (D-203), as a mapped drive on
# Windows is: until now it was mounted with its keeper as owner and mount.cifs'
# default modes (0755), so everyone on the computer could read it with the
# keeper's account on the server. Each kept line that says nothing about modes
# gets file_mode=0700,dir_mode=0700; the keeper is the uid= already in it.
# "Everyone on this PC" is the keeper's choice in Settings › Storage from here
# on. A mounted share is disconnected (let go of when it is in use) and
# connected again, so the new modes hold at once.
# Data disks are left as they are: their owner writes and everyone reads.
fstab=/etc/fstab
marker='# karchy-kept-mount'
# A test's copy; root uses the real one and nothing from the environment.
(( EUID == 0 )) || fstab=${KARCHY_FSTAB:?not root: name a copy of fstab in KARCHY_FSTAB}

grep -qF "$marker" "$fstab" || { echo "no kept share"; exit 0; }

# Writes the new file beside the old one and prints the mount folder of each
# line it changed.
changed=$(python3 -I - "$fstab" "$marker" <<'PY'
import os, sys
path, marker = sys.argv[1], sys.argv[2]
lines, changed = [], []
for line in open(path):
    body = line.rstrip("\n")
    fields = body[: -len(marker)].split() if body.endswith(marker) and not body.lstrip().startswith("#") else []
    if len(fields) < 4:
        lines.append(line)
        continue
    opts = [o for o in fields[3].split(",") if o]
    names = [o.split("=")[0] for o in opts]
    # Without a keeper the share would be root's alone: left as it is. With
    # modes already, the choice was made.
    if "uid" not in names or "dir_mode" in names or "file_mode" in names:
        lines.append(line)
        continue
    at = max(i for i, n in enumerate(names) if n in ("uid", "gid")) + 1
    opts[at:at] = ["file_mode=0700", "dir_mode=0700"]
    fields[3] = ",".join(opts)
    lines.append(" ".join(fields) + " " + marker + "\n")
    changed.append(fields[1].replace("\\040", " ").replace("\\011", "\t"))
if changed:
    with open(path + ".karchy-new", "w") as new:
        new.write("".join(lines))
    os.chmod(path + ".karchy-new", 0o644)
print("\n".join(changed))
PY
) || { echo "couldn't read $fstab"; exit 1; }

[[ -n $changed ]] || { echo "every kept share says who can use it already"; exit 0; }
mv "$fstab.karchy-new" "$fstab" || { echo "couldn't update $fstab"; exit 1; }
echo "kept shares are their keeper's alone now:"
echo "$changed"
(( EUID == 0 )) || exit 0

systemctl daemon-reload
while IFS= read -r target; do
  if findmnt -rn -t cifs --mountpoint "$target" >/dev/null 2>&1; then
    umount "$target" 2>/dev/null || umount -l "$target" 2>/dev/null || echo "couldn't disconnect $target; it gets the new modes when it next connects"
  fi
done <<<"$changed"
if [[ -x /usr/lib/karchy/kept-shares ]]; then
  /usr/lib/karchy/kept-shares || true
fi
