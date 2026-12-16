#!/bin/bash
# karchy-vm's settings and the QEMU command line it builds from them, with a
# stand-in QEMU that prints its arguments: shared folders (one 9p tag each,
# read-only or not, their names and mount points, the credential that tells a
# karchy guest where to mount them, the single share of before and its
# migration), one or two screens, 3D through egl-headless, a VM's state as
# its unit stops, the live figures of `stats`, the changes `watch` names, and
# the units and sockets of VMs in another folder (KARCHY_VM_ROOT), and a VM
# made from a disk image (`create --from`): the settings its partitions
# pick, the images refused, and that a failed copy leaves nothing.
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

mkdir -p "$tmp/bin" "$tmp/home" "$tmp/run" "$tmp/shared,folder" "$tmp/Docs" "$tmp/b/Docs" "$tmp/.hidden" "$tmp/My Stuff"
# Stand-ins: QEMU prints one argument per line; qemu-img makes the file.
# For `create --from`, a made-up image is its disk's first sectors: its
# format is its extension's, a file named <image>.backing or <image>.extent
# beside it names another file it reads, convert copies it (or fails as a
# full disk does, QEMU_IMG_FULL=1) and what convert and resize were asked
# is written down.
cat >"$tmp/bin/qemu-system-x86_64" <<'EOF'
#!/bin/bash
printf '%s\n' "$@"
EOF
cat >"$tmp/bin/qemu-img" <<'EOF'
#!/bin/bash
log=$(dirname "$0")/../qemu-img.log
case $1 in
  create) truncate -s 64 "${@: -2:1}" ;;
  info)
    file=${*: -1}
    [[ -f $file ]] || exit 1
    case ${file##*.} in
      img) format=raw ;;
      luks) format=luks ;;
      *) format=${file##*.} ;;
    esac
    jq -cn --arg format "$format" --argjson size "$(stat -c %s "$file")" \
      --arg backing "$(cat "$file.backing" 2>/dev/null)" --arg extent "$(cat "$file.extent" 2>/dev/null)" \
      '{format: $format, "virtual-size": $size, "actual-size": $size}
        + (if $backing != "" then {"backing-filename": $backing} else {} end)
        + (if $extent != "" then {"format-specific": {data: {extents: [{filename: $extent}]}}} else {} end)'
    ;;
  dd)
    for arg in "$@"; do
      [[ $arg == if=* ]] && in=${arg#if=}
      [[ $arg == of=* ]] && out=${arg#of=}
    done
    head -c 17408 "$in" >"$out"
    ;;
  convert)
    echo "$*" >>"$log"
    if [[ -n ${QEMU_IMG_FULL:-} ]]; then
      : >"${*: -1}"
      echo "qemu-img: error while writing at byte 0: No space left on device" >&2
      exit 1
    fi
    cp "${@: -2:1}" "${*: -1}"
    ;;
  resize) echo "$*" >>"$log" ;;
esac
exit 0
EOF
chmod +x "$tmp/bin/"*
# The messages come from this tree's catalogs, in English (HOME is empty),
# and sizes are written by this tree's command: a runner has no karchy
# installed to find them in.
ln -s "$root/bin/karchy-i18n" "$tmp/bin/karchy-i18n"
ln -s "$root/bin/karchy-format-size" "$tmp/bin/karchy-format-size"
# The running shell is left alone.
printf '#!/bin/bash\nexit 0\n' >"$tmp/bin/karchy-shell"
chmod +x "$tmp/bin/karchy-shell"
export PATH="$tmp/bin:$PATH" HOME=$tmp/home XDG_RUNTIME_DIR=$tmp/run KARCHY_PATH=$root
unset XDG_CONFIG_HOME
vm() { "$root/bin/karchy-vm" "$@"; }

# ---- in ~/VMs
unset KARCHY_VM_ROOT
vm create box --disk 8G >/dev/null
json=$(vm status box --json)
check "defaults" "$(jq -c '[.screens, .folders]' <<<"$json")" '[1,[]]'
check "sockets folder in ~/VMs" "$(jq -r .run <<<"$json")" "$tmp/run/karchy-vm/box"

out=$(vm __run box)
has "one screen" "virtio-vga,id=video0,max_outputs=1" "$out"
has "no window" "none" "$out"
hasnt "no share without one" "-virtfs" "$out"

# The network: QEMU's own by default, where 10.0.2.2 is this computer's
# localhost; passt, with no address that stands for this computer and the
# guest's DNS handed to this computer's resolver when that one is on
# loopback; or none. passt is a program of its own: without it the setting
# says what to install (every other program here, and no passt).
has "net=user by default" "user,id=net0" "$out"
check "net: the three values" "$(vm set box net bridge 2>&1)" "karchy-vm: net is user, passt or none"
mkdir "$tmp/nopasst"
ln -s /usr/bin/* "$tmp/nopasst/" 2>/dev/null
rm -f "$tmp/nopasst"/passt*
check "net=passt without passt says what to install" "$(PATH="$tmp/bin:$root/bin:$tmp/nopasst" vm set box net passt 2>&1)" \
  "karchy-vm: net=passt needs passt, which is not installed: sudo pacman -S passt"
check "…and the setting stays" "$(vm status box --json | jq -r .net)" "user"
printf '#!/bin/bash\n' >"$tmp/bin/passt"
chmod +x "$tmp/bin/passt"
export KARCHY_VM_RESOLV_CONF=$tmp/resolv.conf
printf '# made by a test\nnameserver 127.0.0.53\nnameserver 192.168.1.1\n' >"$KARCHY_VM_RESOLV_CONF"
vm set box net passt >/dev/null
out=$(vm __run box)
has "net=passt: nothing stands for this computer, and names go to its resolver" \
  "passt,id=net0,map-host-loopback=none,dns=169.254.1.1,dns-forward=169.254.1.1,dns-host=127.0.0.53" "$out"
has "net=passt: the same network card" "virtio-net-pci,netdev=net0" "$out"
hasnt "net=passt: not QEMU's own network" "user,id=net0" "$out"
printf 'nameserver 192.168.1.1\n' >"$KARCHY_VM_RESOLV_CONF"
has "net=passt: a resolver on the network is the guest's as it is" "passt,id=net0,map-host-loopback=none" "$(vm __run box)"
vm set box net none >/dev/null
out=$(vm __run box)
hasnt "net=none: no network" "netdev" "$out"
# A value written by hand that karchy vm doesn't know gives no network.
sed -i 's/^net=.*/net=bridge/' "$tmp/home/VMs/box/vm.conf"
hasnt "an unknown net value: no network" "netdev" "$(vm __run box)"
vm set box net user >/dev/null
hasnt "no credential without one" "-fw_cfg" "$out"

# ---- shared folders
conf=$tmp/home/VMs/box/vm.conf
check "share must exist" "$(vm share add box "$tmp/nowhere" 2>&1)" "karchy-vm: no such folder: $tmp/nowhere"
check "add names it after the folder" "$(vm share add box "$tmp/shared,folder")" "'box' shares $tmp/shared,folder as 'shared-folder'."
vm share add box "$tmp/Docs" --name docs --read-only --at /home/u/Docs/ >/dev/null
vm share add box "$tmp/Docs" >/dev/null
vm share add box "$tmp/b/Docs" >/dev/null
vm share add box "$tmp/.hidden" >/dev/null
vm share add box "$tmp/My Stuff" --at "/home/u/My Stuff" >/dev/null
check "names: unique, safe, from the folder" "$(vm share list box --json | jq -r '[.[].name] | join(" ")')" "shared-folder docs Docs Docs-2 hidden My-Stuff"
check "the file's lines" "$(grep '^folder=' "$conf" | head -n 2)" "folder=shared-folder|rw||$tmp/shared,folder"$'\n'"folder=docs|ro|/home/u/Docs|$tmp/Docs"
check "no old keys written" "$(grep -c '^share' "$conf")" "0"

check "name taken" "$(vm share add box "$tmp/Docs" --name docs 2>&1)" "karchy-vm: 'box' already shares a folder called 'docs'"
check "name with a space" "$(vm share add box "$tmp/Docs" --name 'my docs' 2>&1)" "karchy-vm: 'my docs' is not a valid shared folder name: use letters, digits, '.', '_' and '-' (up to 31)"
check "name of 32" "$(vm share add box "$tmp/Docs" --name "$(printf 'a%.0s' {1..32})" 2>&1 | cut -c1-30)" "karchy-vm: 'aaaaaaaaaaaaaaaaaa"
vm share add box "$tmp/Docs" --name "$(printf 'a%.0s' {1..31})" >/dev/null
check "name of 31" "$(vm share list box --json | jq -r '.[-1].name | length')" "31"
vm share remove box "$(printf 'a%.0s' {1..31})" >/dev/null
rule="a mount point is a folder in /mnt, /media or /srv, or one inside a home (/home/<person>/<folder>)"
check "relative mount point" "$(vm share add box "$tmp/Docs" --at docs 2>&1)" "karchy-vm: docs can't be a mount point: $rule"
check "mount point over the system" "$(vm share add box "$tmp/Docs" --at /usr/local/x 2>&1)" "karchy-vm: /usr/local/x can't be a mount point: $rule"
# Every place outside the rule is refused, by the host as by the guest
# (tests/root-helpers.sh runs the guest's side against the same list).
while IFS= read -r at; do
  check "mount point $(printf '%q' "$at") refused" "$(vm share add box "$tmp/Docs" --at "$at" 2>&1 | grep -c "can't be a mount point")" "1"
done <"$root/tests/vm-mount-points.refused"
while IFS= read -r at; do
  check "mount point $at taken" "$(vm share add box "$tmp/Docs" --name probe --at "$at" >/dev/null 2>&1 && vm share list box --json | jq -r '.[] | select(.name == "probe") | .at'; vm share remove box probe >/dev/null 2>&1)" "$at"
done <"$root/tests/vm-mount-points.allowed"
check "the old set key points to share" "$(vm set box share "$tmp/Docs" 2>&1)" "karchy-vm: shared folders are set with: karchy vm share add|set|remove box ..."

json=$(vm status box --json)
check "status: a folder" "$(jq -c '.folders[1] | [.name, .path, .read_only, .at, .mount_point]' <<<"$json")" "[\"docs\",\"$tmp/Docs\",true,\"/home/u/Docs\",\"/home/u/Docs\"]"
check "status: mounted at /mnt/<name> by default" "$(jq -r '.folders[0].mount_point' <<<"$json")" "/mnt/shared-folder"
check "mount command" "$(jq -r '.folders[1].mount_command' <<<"$json")" "sudo mkdir -p /home/u/Docs && sudo mount -t 9p -o trans=virtio,version=9p2000.L,ro docs /home/u/Docs"
check "mount command, quoted" "$(jq -r '.folders[5].mount_command' <<<"$json")" "sudo mkdir -p '/home/u/My Stuff' && sudo mount -t 9p -o trans=virtio,version=9p2000.L My-Stuff '/home/u/My Stuff'"

vm set box screens 2 >/dev/null
check "screens 1 or 2" "$(vm set box screens 3 2>&1)" "karchy-vm: screens is 1 or 2"
out=$(vm __run box)
has "two screens" "virtio-vga,id=video0,max_outputs=2" "$out"
has "read-write share, comma doubled" "local,path=$tmp/shared,,folder,mount_tag=shared-folder,security_model=none" "$out"
has "read-only share" "local,path=$tmp/Docs,mount_tag=docs,security_model=none,readonly=on" "$out"
check "one 9p device each" "$(grep -c '^-virtfs$' <<<"$out")" "6"
has "the credential" "name=opt/io.systemd.credentials/karchy.vm.folders,file=$tmp/run/karchy-vm/box/folders" "$out"
check "the credential's lines" "$(sed -n 1,2p "$tmp/run/karchy-vm/box/folders")" $'shared-folder\trw\t\ndocs\tro\t/home/u/Docs'
check "a mount point with a space" "$(sed -n 6p "$tmp/run/karchy-vm/box/folders")" $'My-Stuff\trw\t/home/u/My Stuff'

vm share set box docs --read-write --at none >/dev/null
check "set: read-write, default place" "$(vm share list box --json | jq -c '.[1] | [.read_only, .at, .mount_point]')" '[false,"","/mnt/docs"]'
vm share set box docs --read-only >/dev/null
check "set: mode only" "$(vm share list box --json | jq -c '.[1] | [.read_only, .at]')" '[true,""]'
check "set: unknown" "$(vm share set box nope --read-only 2>&1)" "karchy-vm: 'box' has no shared folder called 'nope' (karchy vm share list box)"
vm share remove box shared-folder >/dev/null
check "remove keeps the order" "$(vm share list box --json | jq -r '[.[].name] | join(" ")')" "docs Docs Docs-2 hidden My-Stuff"
for n in docs Docs Docs-2 hidden My-Stuff; do vm share remove box "$n" >/dev/null; done
out=$(vm __run box)
hasnt "all removed" "-virtfs" "$out"
hasnt "no credential left" "-fw_cfg" "$out"

# The single share of before reads as the folder "share", its old tag; the
# next save writes it in the new form.
printf '%s\n' "share=$tmp/Docs" share_readonly=yes >>"$conf"
check "old share read" "$(vm share list box --json | jq -c '.[] | [.name, .path, .read_only]')" "[\"share\",\"$tmp/Docs\",true]"
has "old share's tag" "local,path=$tmp/Docs,mount_tag=share,security_model=none,readonly=on" "$(vm __run box)"
vm set box cpus 1 >/dev/null
check "old share rewritten" "$(grep -E '^(share|folder)' "$conf")" "folder=share|ro||$tmp/Docs"
vm share remove box share >/dev/null

# The migration turns the old lines into the new one, once.
migration=$(ls "$root"/migrations/user/*-vm-shared-folders.sh)
printf '%s\n' "share=$tmp/Docs" share_readonly=no >>"$conf"
cp "$conf" "$tmp/old.conf"
mkdir -p "$tmp/home/VMs/empty"
printf '%s\n' os=linux share= share_readonly=no >"$tmp/home/VMs/empty/vm.conf"
bash -e "$migration"
check "migrated" "$(grep -E '^(share|folder)' "$conf")" "folder=share|rw||$tmp/Docs"
check "migrated: rest kept" "$(grep -vE '^(share|folder)' "$conf")" "$(grep -vE '^(share|folder)' "$tmp/old.conf")"
check "migrated: no share" "$(cat "$tmp/home/VMs/empty/vm.conf")" "os=linux"
cp "$conf" "$tmp/once.conf"
bash -e "$migration"
check "migration is idempotent" "$(cmp -s "$conf" "$tmp/once.conf" && echo same)" "same"
check "migrated share read" "$(vm share list box --json | jq -r '.[].name')" "share"
rm -rf "$tmp/home/VMs/empty"
vm share remove box share >/dev/null

if compgen -G '/dev/dri/renderD*' >/dev/null; then
  vm set box gl yes >/dev/null
  out=$(vm __run box)
  has "3D device" "virtio-vga-gl,id=video0,max_outputs=2" "$out"
  has "3D read back" "egl-headless,rendernode=$(compgen -G '/dev/dri/renderD*' | sort | head -n 1)" "$out"
  hasnt "no GL in SPICE" "gl=on" "$out"
else
  echo "skip: no render node here for the 3D lines"
fi

# ---- state and live figures, against a stand-in systemd: FAKE_STATE is
# every unit's ActiveState, FAKE_PID its main process
mkdir -p "$tmp/fake"
cat >"$tmp/fake/systemctl" <<'EOF'
#!/bin/bash
case " $* " in
  *" -p ActiveState "*) echo "${FAKE_STATE:-inactive}" ;;
  *" -p MainPID "*) for u in "$@"; do [[ $u == *.service ]] && printf '%s\n\n' "${FAKE_PID:-0}"; done ;;
esac
exit 0
EOF
chmod +x "$tmp/fake/systemctl"
fake() { PATH="$tmp/fake:$PATH" "$root/bin/karchy-vm" "$@"; }
mkdir -p "$tmp/run/karchy-vm/box"
check "stopping while its sockets are there" "$(FAKE_STATE=deactivating fake status box --json | jq -r .state)" "stopping"
rm -rf "$tmp/run/karchy-vm/box"
check "off once ExecStopPost took its sockets" "$(FAKE_STATE=deactivating fake status box --json | jq -r .state)" "stopped"
check "running" "$(FAKE_STATE=active fake status box --json | jq -r .state)" "running"

# A guest that ignores the shutdown: exit 4, said by status until a new
# request or its screen. QMP answers through a stand-in socat; the
# notification and the viewer are stand-ins too.
printf '#!/bin/bash\ncat >/dev/null; printf "%%s\\n" "{\\"return\\": {}}" "{\\"return\\": {}}"\n' >"$tmp/fake/socat"
printf '#!/bin/bash\nexit 0\n' | tee "$tmp/fake/karchy-notification-send" "$tmp/fake/spicy" "$tmp/fake/uwsm-app" >/dev/null
chmod +x "$tmp/fake/"*
mkdir -p "$tmp/run/karchy-vm/box"
python3 -c 'import socket, sys; socket.socket(socket.AF_UNIX).bind(sys.argv[1])' "$tmp/run/karchy-vm/box/qmp.sock"
python3 -c 'import socket, sys; socket.socket(socket.AF_UNIX).bind(sys.argv[1])' "$tmp/run/karchy-vm/box/spice.sock"
check "status: shut down as asked" "$(FAKE_STATE=active fake status box --json | jq .shutdown_ignored)" "false"
FAKE_STATE=active fake stop box --timeout 0 >/dev/null 2>&1
check "stop: the guest ignored it" "$?" "4"
check "status: didn't shut down" "$(FAKE_STATE=active fake status box --json | jq .shutdown_ignored)" "true"
check "list: the same" "$(FAKE_STATE=active fake list --json | jq '.[0].shutdown_ignored')" "true"
FAKE_STATE=active fake open box
check "showing its screen clears it" "$(FAKE_STATE=active fake status box --json | jq .shutdown_ignored)" "false"
FAKE_STATE=active fake stop box --timeout 0 >/dev/null 2>&1
check "status: off, nothing to say" "$(FAKE_STATE=inactive fake status box --json | jq .shutdown_ignored)" "false"
out=$(FAKE_STATE=active fake restart box --timeout 0 2>&1)
check "restart: fails as stop does" "$?" "4"
hasnt "restart: no start after it" "Started" "$out"
rm -rf "$tmp/run/karchy-vm/box"

# ---- clone: the whole folder under the new name, the original untouched
src=$tmp/home/VMs/box
mkdir -p "$src/tpm" "$src/snapshots"
echo tpm-state >"$src/tpm/tpm2-00.permall"
echo vars >"$src/vars.fd"
echo snap-vars >"$src/snapshots/one.vars.fd"
vm share add box "$tmp/Docs" --name docs >/dev/null
check "clone" "$(vm clone box copy)" "Cloned 'box' as 'copy'."
for f in disk.qcow2 vars.fd tpm/tpm2-00.permall snapshots/one.vars.fd; do
  check "clone: $f" "$(cmp -s "$src/$f" "$tmp/home/VMs/copy/$f" && echo same)" "same"
done
check "clone: its own name in vm.conf" "$(head -n 1 "$tmp/home/VMs/copy/vm.conf")" "# karchy VM settings; edit with: karchy vm set copy <key> <value>"
check "clone: the same settings" "$(vm status copy --json | jq -c '[.os, .ram, .cpus, (.folders | map(.name))]')" "$(vm status box --json | jq -c '[.os, .ram, .cpus, (.folders | map(.name))]')"
check "clone: listed" "$(vm list --json | jq -r '[.[].name] | join(" ")')" "box copy"
check "clone: nothing hidden left" "$(find "$tmp/home/VMs" -maxdepth 1 -name '.*' | wc -l)" "0"
check "clone: name taken" "$(vm clone box copy 2>&1)" "karchy-vm: 'copy' already exists ($tmp/home/VMs/copy)"
check "clone: a bad name" "$(vm clone box 'my copy' 2>&1)" "karchy-vm: 'my copy' is not a valid name: use letters, digits, '.', '_' and '-' (up to 40)"
check "clone: not while it runs" "$(FAKE_STATE=active fake clone box other 2>&1)" "karchy-vm: 'box' is running; stop it first (karchy vm stop box)"
check "clone: nothing made" "$([[ -e $tmp/home/VMs/other ]] && echo made || echo none)" "none"
check "clone: its refusal kept for the window" "$(vm status box --json | jq -c '[.busy, .failed.action, .failed.message]')" "[null,\"clone\",\"'box' is running; stop it first (karchy vm stop box)\"]"
rm -rf "$tmp/home/VMs/copy" "$src/tpm" "$src/snapshots" "$src/vars.fd"
vm share remove box docs >/dev/null

# ---- what is being done to a VM and what failed, one record for every
# reader (the panel, the window, status)
printf '#!/bin/bash\n[[ $1 == snapshot ]] && sleep 2\nexit 0\n' >"$tmp/fake/qemu-img"
chmod +x "$tmp/fake/qemu-img"
fake snapshot create box slow >/dev/null &
slow=$!
for _ in {1..50}; do [[ -f $tmp/run/karchy-vm/box.op ]] && break; sleep 0.1; done
check "busy: said while it runs" "$(vm status box --json | jq -c '[.busy.action, .busy.since > 0, .failed]')" '["snapshot-create",true,null]'
check "busy: another change waits" "$(vm set box cpus 2 2>&1)" "karchy-vm: 'box' is busy with another change; try again once it is done"
check "busy: the wait isn't the first one's failure" "$(vm status box --json | jq -c '[.busy.action, .failed]')" '["snapshot-create",null]'
wait "$slow"
check "busy: gone when done" "$(vm status box --json | jq -c '[.busy, .failed]')" "[null,null]"
rm -f "$tmp/fake/qemu-img"
vm set box cpus x >/dev/null 2>&1
check "failed: what and why" "$(vm status box --json | jq -c '[.failed.action, .failed.message, .failed.at > 0]')" '["set:cpus","cpus takes a number",true]'
vm set box cpus 2 >/dev/null
check "failed: cleared by the next change" "$(vm status box --json | jq .failed)" "null"
vm set box cpus x >/dev/null 2>&1
vm __dismiss box
check "failed: cleared by __dismiss" "$(vm status box --json | jq .failed)" "null"
echo "clone 1 999999" >"$tmp/run/karchy-vm/box.op"
check "busy: not after its command died" "$(vm status box --json | jq .busy)" "null"
check "busy: a dead one's record is taken over" "$(vm set box cpus 1)" "box: cpus=1"
check "busy: nothing left" "$(find "$tmp/run/karchy-vm" -maxdepth 1 -name 'box.*' -o -maxdepth 1 -name '.err.*' | wc -l)" "0"

# stats: this test's own shell stands in for QEMU.
out=$(FAKE_STATE=active FAKE_PID=$$ timeout 5 "$BASH" -c 'PATH="'"$tmp/fake"':$PATH" "$0" stats | head -n 2' "$root/bin/karchy-vm")
check "stats: no CPU in the first line" "$(sed -n 1p <<<"$out" | jq -c '.box.cpu')" "null"
check "stats: memory" "$(sed -n 1p <<<"$out" | jq '.box.memory > 0')" "true"
check "stats: CPU in the next, a share" "$(sed -n 2p <<<"$out" | jq '.box.cpu | type == "number" and . >= 0 and . <= 100')" "true"
check "stats: nothing running" "$(FAKE_PID=0 timeout 5 "$BASH" -c 'PATH="'"$tmp/fake"':$PATH" "$0" stats | head -n 1' "$root/bin/karchy-vm")" "{}"

# watch: a line for a change by hand, none for a running VM's TPM.
if command -v inotifywait >/dev/null; then
  vm watch >"$tmp/watch.out" 2>&1 &
  watcher=$!
  for _ in {1..50}; do grep -q ready "$tmp/watch.out" 2>/dev/null && break; sleep 0.1; done
  sleep 0.3
  mkdir -p "$tmp/home/VMs/box/tpm"
  echo state >"$tmp/home/VMs/box/tpm/tpm2-00.permall"
  echo cpus=2 >>"$tmp/home/VMs/box/vm.conf"
  mkdir -p "$tmp/run/karchy-vm/other"
  sleep 0.5
  kill "$watcher" 2>/dev/null
  wait "$watcher" 2>/dev/null
  has "watch: ready first" "ready" "$(head -n 1 "$tmp/watch.out")"
  has "watch: vm.conf changed" "CLOSE_WRITE,CLOSE $tmp/home/VMs/box/vm.conf" "$(cat "$tmp/watch.out")"
  has "watch: a VM started" "CREATE,ISDIR $tmp/run/karchy-vm/other" "$(cat "$tmp/watch.out")"
  hasnt "watch: not the TPM" "tpm2-00" "$(cat "$tmp/watch.out")"
  rm -rf "$tmp/home/VMs/box/tpm" "$tmp/run/karchy-vm/other"
else
  echo "skip: no inotifywait here for watch"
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

# ---- a VM from a disk image
# A disk's first sectors: an MBR with one partition of a type, or a GPT with
# partitions of these type GUIDs (as the disk holds them).
mbr() {
  truncate -s 17408 "$1"
  printf '%b' "\\x$2" | dd of="$1" bs=1 seek=450 conv=notrunc status=none
  printf '\x55\xaa' | dd of="$1" bs=1 seek=510 conv=notrunc status=none
}
gpt() {
  local file=$1 n=0 guid
  shift
  mbr "$file" ee
  printf 'EFI PART' | dd of="$file" bs=1 seek=512 conv=notrunc status=none
  for guid in "$@"; do
    printf '%b' "$(sed 's/../\\x&/g' <<<"$guid")" | dd of="$file" bs=1 seek=$((1024 + 128 * n)) conv=notrunc status=none
    n=$((n + 1))
  done
}
esp=28732ac11ff8d211ba4b00a0c93ec93b msr=16e3c9e35c0bb84d817df92df00215ae
biosboot=4861682149646f6e744e656564454649 data=af3dc60f838472478e793d69d8477de4
images=$tmp/images
mkdir -p "$images/other"
# How many entries of ~/VMs match a pattern, hidden ones too.
left() { find "$tmp/home/VMs" -mindepth 1 -maxdepth 1 -name "$1" | wc -l; }
conf_of() { grep -E "^($2)=" "$tmp/home/VMs/$1/vm.conf" | tr '\n' ' '; }
# Refused with exit 5, and nothing of the VM is left.
refused() {
  local label=$1 want=$2 out code=0
  shift 2
  out=$(vm create imported "$@" 2>&1) || code=$?
  check "$label: exit" "$code" 5
  check "$label: said" "$out" "karchy-vm: $want"
  check "$label: nothing left" "$(left '*imported*')" 0
}

gpt "$images/debian.qcow2" "$esp" "$data"
out=$(vm create deb --from "$images/debian.qcow2")
has "import: how it boots" "Copied debian.qcow2 as the disk of 'deb', which starts with UEFI firmware and a VirtIO disk. If it doesn't boot, try the other: karchy vm set deb uefi no, karchy vm set deb disk_bus sata" "$out"
check "import: its last line is the VM" "$(tail -n 1 <<<"$out")" "Created 'deb' in $tmp/home/VMs/deb (linux, 2 CPUs, 4G RAM, 0 B disk)."
check "import: QEMU's own format keeps VirtIO" "$(conf_of deb 'os|disk_bus|uefi')" "os=linux disk_bus=virtio uefi=yes "
check "import: the disk is a copy" "$(cmp "$images/debian.qcow2" "$tmp/home/VMs/deb/disk.qcow2" && echo same)" same
check "import: converted from its format" "$(tail -n 1 "$tmp/qemu-img.log")" "convert -f qcow2 -O qcow2 $images/debian.qcow2 $tmp/home/VMs/.deb.new/disk.qcow2"
check "import: UEFI variables" "$([[ -f $tmp/home/VMs/deb/vars.fd ]] && echo yes)" yes
check "import: no half-made folder" "$(left '.*')" 0
check "import: no record left" "$(vm status deb --json | jq -c '[.busy, .failed]')" "[null,null]"

gpt "$images/ubuntu.vmdk" "$esp" "$data"
vm create ubuntu --from "$images/ubuntu.vmdk" --disk 1G >/dev/null
check "import: another program's Linux gets SATA" "$(conf_of ubuntu 'os|disk_bus|uefi')" "os=linux disk_bus=sata uefi=yes "
check "import: --disk grows the copy" "$(tail -n 1 "$tmp/qemu-img.log")" "resize -q $tmp/home/VMs/.ubuntu.new/disk.qcow2 1G"
out=$(vm create small --from "$images/ubuntu.vmdk" --disk 1K 2>&1)
check "import: --disk is no smaller than the image" "$?: $out" "1: karchy-vm: --disk can't be smaller than the disk in 'ubuntu.vmdk' (17 KB)"

mbr "$images/old.vdi" 83
has "import: the other choices by name" "Copied old.vdi as the disk of 'old', which starts with BIOS firmware and a SATA disk. If it doesn't boot, try the other: karchy vm set old uefi yes, karchy vm set old disk_bus virtio" \
  "$(vm create old --from "$images/old.vdi" --iso "$images/debian.qcow2")"
check "import: an MBR disk boots by BIOS" "$(conf_of old 'os|disk_bus|uefi|secureboot')" "os=linux disk_bus=sata uefi=no secureboot=no "
check "import: an ISO goes in the drive beside it" "$(conf_of old iso)" "iso=$images/debian.qcow2 "
check "import: no UEFI variables then" "$([[ -e $tmp/home/VMs/old/vars.fd ]] || echo none)" none
check "import: Secure Boot needs UEFI" "$(vm create sb --from "$images/old.vdi" --secureboot 2>&1)" "karchy-vm: Secure Boot needs uefi=yes"
mbr "$images/efi.qcow2" ef
vm create efimbr --from "$images/efi.qcow2" >/dev/null
check "import: an MBR disk with an EFI partition boots by UEFI" "$(conf_of efimbr uefi)" "uefi=yes "
gpt "$images/grub.qcow2" "$biosboot" "$data"
vm create grub --from "$images/grub.qcow2" >/dev/null
check "import: a GPT disk with only a BIOS boot partition boots by BIOS" "$(conf_of grub uefi)" "uefi=no "
gpt "$images/both.qcow2" "$biosboot" "$esp" "$data"
vm create both --from "$images/both.qcow2" >/dev/null
check "import: with both, UEFI" "$(conf_of both uefi)" "uefi=yes "

gpt "$images/pc.vhdx" "$esp" "$msr" "$data"
vm create pc --from "$images/pc.vhdx" >/dev/null
check "import: Windows' partitions pick Windows" "$(conf_of pc 'os|disk_bus|nic|uefi|secureboot|tpm')" "os=windows disk_bus=sata nic=e1000e uefi=yes secureboot=yes tpm=yes "
vm create pc2 --from "$images/pc.vhdx" --os linux >/dev/null
check "import: --os decides" "$(conf_of pc2 'os|nic')" "os=linux nic=virtio "
mbr "$images/xp.vpc" 07
vm create xp --from "$images/xp.vpc" >/dev/null
check "import: an NTFS partition too" "$(conf_of xp 'os|uefi|secureboot|tpm')" "os=windows uefi=no secureboot=no tpm=yes "
check "import: what the window reads" "$(vm __image "$images/pc.vhdx" | jq -c .)" \
  "{\"path\":\"$images/pc.vhdx\",\"format\":\"vhdx\",\"size\":17408,\"used\":17408,\"firmware\":\"uefi\",\"os\":\"windows\"}"

refused "no image" "no such disk image: $images/none.qcow2" --from "$images/none.qcow2"
cp "$images/debian.qcow2" "$images/overlay.qcow2"
echo base.qcow2 >"$images/overlay.qcow2.backing"
refused "an image on another" "'overlay.qcow2' reads another file (base.qcow2), so it isn't copied. Make it one whole image with the tool that made it first" --from "$images/overlay.qcow2"
# A VMDK's parts are .vmdk files beside it; one elsewhere, or one that only
# points elsewhere, would put that file on the guest's disk.
cp "$images/ubuntu.vmdk" "$images/parts.vmdk"
cp "$images/ubuntu.vmdk" "$images/parts-s001.vmdk"
echo parts-s001.vmdk >"$images/parts.vmdk.extent"
vm create parts --from "$images/parts.vmdk" >/dev/null
check "import: a VMDK in parts" "$(conf_of parts disk_bus)" "disk_bus=sata "
echo "$images/other/secret.vmdk" >"$images/parts.vmdk.extent"
refused "a part elsewhere" "'parts.vmdk' reads another file ($images/other/secret.vmdk), so it isn't copied. Make it one whole image with the tool that made it first" --from "$images/parts.vmdk"
echo secret >"$images/other/id_key"
ln -s "$images/other/id_key" "$images/parts-flat.vmdk"
echo parts-flat.vmdk >"$images/parts.vmdk.extent"
refused "a part that is a link out" "'parts.vmdk' reads another file ($images/other/id_key), so it isn't copied. Make it one whole image with the tool that made it first" --from "$images/parts.vmdk"
truncate -s 40000 "$images/installer.img"
printf 'CD001' | dd of="$images/installer.img" bs=1 seek=32769 conv=notrunc status=none
refused "an ISO" "'installer.img' is an installer ISO; give it with --iso" --from "$images/installer.img"
echo notes >"$images/notes.img"
refused "any other file" "'notes.img' isn't a disk image a VM can start from (qcow2, raw, VMDK, VDI, VHDX or VHD)" --from "$images/notes.img"
cp "$images/debian.qcow2" "$images/locked.luks"
refused "a format QEMU has but a VM doesn't start from" "'locked.luks' isn't a disk image a VM can start from (qcow2, raw, VMDK, VDI, VHDX or VHD)" --from "$images/locked.luks"

out=$(QEMU_IMG_FULL=1 vm create full --from "$images/debian.qcow2" 2>&1)
check "import: a copy that fails" "$?: $out" "1: karchy-vm: could not copy 'debian.qcow2': error while writing at byte 0: No space left on device"
check "import: it leaves nothing" "$(left '*full*')" 0
check "import: the image is as it was" "$(od -An -c -j512 -N8 "$images/debian.qcow2" | tr -d ' ')" "EFIPART"
vm create empty >/dev/null
check "create: no half-made folder either" "$(left '.*')" 0
check "create: an empty disk still" "$(stat -c %s "$tmp/home/VMs/empty/disk.qcow2") $(conf_of empty 'disk_bus|uefi')" "64 disk_bus=virtio uefi=yes "

echo "karchy-vm: $pass passed, $failures failed"
((failures == 0))
