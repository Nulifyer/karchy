#!/bin/bash
# karchy-vm's settings and the QEMU command line it builds from them, with a
# stand-in QEMU that prints its arguments: the shared folder (9p tag
# "share", read-only or not), one or two screens, 3D through egl-headless,
# and the units and sockets of VMs in another folder (KARCHY_VM_ROOT).
# Usage: tests/karchy-vm.sh [repo root]
# shellcheck disable=SC2001 # the indent of a printed block
set -uo pipefail
root=$(realpath "${1:-.}")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
pass=0 failures=0
check() { if [[ $2 == "$3" ]]; then pass=$((pass + 1)); else failures=$((failures + 1)); echo "FAIL: $1: got [$2] want [$3]"; fi; }
has() { if grep -qxF -- "$2" <<<"$3"; then pass=$((pass + 1)); else failures=$((failures + 1)); echo "FAIL: $1: no line [$2] in:"; sed 's/^/    /' <<<"$3"; fi; }
hasnt() { if ! grep -qF -- "$2" <<<"$3"; then pass=$((pass + 1)); else failures=$((failures + 1)); echo "FAIL: $1: [$2] is there"; fi; }

mkdir -p "$tmp/bin" "$tmp/home" "$tmp/run" "$tmp/shared,folder"
# Stand-ins: QEMU prints one argument per line; qemu-img makes the file.
cat >"$tmp/bin/qemu-system-x86_64" <<'EOF'
#!/bin/bash
printf '%s\n' "$@"
EOF
cat >"$tmp/bin/qemu-img" <<'EOF'
#!/bin/bash
[[ $1 == create ]] && truncate -s 64 "${@: -2:1}"
exit 0
EOF
chmod +x "$tmp/bin/"*
export PATH="$tmp/bin:$PATH" HOME=$tmp/home XDG_RUNTIME_DIR=$tmp/run
vm() { "$root/bin/karchy-vm" "$@"; }

# ---- in ~/VMs
unset KARCHY_VM_ROOT
vm create box --disk 8G >/dev/null
json=$(vm status box --json)
check "defaults" "$(jq -r '[.screens, .share, .share_readonly] | @tsv' <<<"$json")" $'1\t\tno'
check "sockets folder in ~/VMs" "$(jq -r .run <<<"$json")" "$tmp/run/karchy-vm/box"

out=$(vm __run box)
has "one screen" "virtio-vga,id=video0,max_outputs=1" "$out"
has "no window" "none" "$out"
hasnt "no share without one" "-virtfs" "$out"

check "share must exist" "$(vm set box share "$tmp/nowhere" 2>&1)" "karchy-vm: no such folder: $tmp/nowhere"
vm set box share "$tmp/shared,folder" >/dev/null
vm set box screens 2 >/dev/null
check "screens 1 or 2" "$(vm set box screens 3 2>&1)" "karchy-vm: screens is 1 or 2"
out=$(vm __run box)
has "two screens" "virtio-vga,id=video0,max_outputs=2" "$out"
has "read-write share, comma doubled" "local,path=$tmp/shared,,folder,mount_tag=share,security_model=none" "$out"
vm set box share_readonly yes >/dev/null
out=$(vm __run box)
has "read-only share" "local,path=$tmp/shared,,folder,mount_tag=share,security_model=none,readonly=on" "$out"
check "status shows the share" "$(vm status box --json | jq -r '[.share, .share_readonly, .screens] | @tsv')" "$tmp/shared,folder"$'\tyes\t2'
vm set box share none >/dev/null
hasnt "share removed" "-virtfs" "$(vm __run box)"

if compgen -G '/dev/dri/renderD*' >/dev/null; then
  vm set box gl yes >/dev/null
  out=$(vm __run box)
  has "3D device" "virtio-vga-gl,id=video0,max_outputs=2" "$out"
  has "3D read back" "egl-headless,rendernode=$(compgen -G '/dev/dri/renderD*' | sort | head -n 1)" "$out"
  hasnt "no GL in SPICE" "gl=on" "$out"
else
  echo "skip: no render node here for the 3D lines"
fi

# ---- in another folder: its own units and sockets, out of ~/VMs' list
export KARCHY_VM_ROOT=$tmp/tests
vm create box --disk 8G >/dev/null
prefix=$(printf '%s' "$KARCHY_VM_ROOT" | sha256sum | cut -c1-8)
check "sockets folder elsewhere" "$(vm status box --json | jq -r .run)" "$tmp/run/karchy-vm/$prefix-box"
has "its QMP socket" "unix:$tmp/run/karchy-vm/$prefix-box/qmp.sock,server=on,wait=off" "$(vm __run box)"
check "listed in its own folder" "$(vm list --json | jq -r '.[].path')" "$tmp/tests/box"
unset KARCHY_VM_ROOT
check "not in ~/VMs' list" "$(vm list --json | jq -r '.[].path')" "$tmp/home/VMs/box"

echo "karchy-vm: $pass passed, $failures failed"
((failures == 0))
