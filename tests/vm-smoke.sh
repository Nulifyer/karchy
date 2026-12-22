#!/bin/bash
# karchy installed in a VM and started as a person first meets it: the
# unattended install, the disk password, the desktop. checks.yml's vm job
# runs it on every push to main before nightly publishes; it runs the same
# way by hand.
#
# Usage: tests/vm-smoke.sh [--name NAME] [--out DIR] [--update [--from stable]] [--keep]
#
#   (default)  install from out/repo-dev (packaging/ci/dev-repo builds it),
#              then start the machine and check it
#   --update   install nightly as published on GitHub, start it, then point
#              it at out/repo-dev and run `karchy update` as its person
#              would, restart and check it: the path karchy machines take.
#              The update installs no .pacnew, runs each new migration once,
#              and a second update finds nothing to do
#   --from stable
#              with --update: the machine is stable as published instead,
#              installed by stable's own installer (the tree of the tag
#              repo-stable), so the update is the one stable's machines take
#              when this build is promoted: every migration since stable, by
#              stable's updater
#   --name     the VM (default ci-smoke, or ci-update, ci-update-stable with
#              --update); a test VM of that name is replaced, a VM of the
#              user's of that name stops the test
#   --out      where the results go (default out/vm-smoke/<name>): the
#              install log, checks.txt, the journals, screenshots, and for
#              an install that fails or runs out of time its detailed log
#              (karchy-install.log: each step's commands and their output)
#   --keep     leave the VM (stopped) instead of deleting it
#
# A check passes when the machine reaches each point with nothing failed:
# the install exits 0; the boot asks for the disk password and takes it;
# `systemctl is-system-running` is running, with no failed unit, also among
# the person's own; Hyprland and the shell run, the shell answers its IPC
# ping, Hyprland reports no config errors, and the shell logs no ERROR and
# no plugin that failed to load (a warning in its log, but a bar without
# that icon or panel). The
# screen is kept as a picture at each start. The checks after nightly's own
# start, before an update, are written down but don't fail the run: a fix
# for a broken nightly must still be able to reach it.
#
# Needs: tools/vm's tools (KVM, QEMU, OVMF, jq, python3), the Arch ISO
# (tools/vm fetch), and `tools/vm repo` serving out/ on KARCHY_VM_REPO_PORT
# (8090). The checkout is the VM's shared folder, as tools/vm shares it.
# Exit status: 0 when every check passed, 1 otherwise.

set -uo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
name="" out="" update=false keep=false from=nightly
while (($#)); do
  case $1 in
    --name) name=${2:?}; shift ;;
    --out) out=${2:?}; shift ;;
    --update) update=true ;;
    --from)
      from=${2:?}
      [[ $from == nightly || $from == stable ]] || { echo "vm-smoke: --from takes nightly or stable" >&2; exit 2; }
      shift
      ;;
    --keep) keep=true ;;
    -h | --help) sed -n '2,/^$/s/^# \{0,1\}//p' "$0"; exit 0 ;;
    *) echo "vm-smoke: unknown option $1" >&2; exit 2 ;;
  esac
  shift
done
[[ $from == nightly || $update == true ]] || { echo "vm-smoke: --from goes with --update" >&2; exit 2; }
if [[ -z $name ]]; then
  if [[ $update == false ]]; then
    name=ci-smoke
  elif [[ $from == stable ]]; then
    name=ci-update-stable
  else
    name=ci-update
  fi
fi
out=$(realpath -m "${out:-$root/out/vm-smoke/$name}")
port=${KARCHY_VM_REPO_PORT:-8090}
password=karchy-test
install_limit=${KARCHY_SMOKE_INSTALL_MINUTES:-45}
vm_root=${KARCHY_VM_DIR:-$HOME/VMs}

rm -rf "$out"
mkdir -p "$out"
failures=0 strict=true

say() { echo "== $(date -u +%T) $*"; }
ok() { echo "ok   $*" | tee -a "$out/checks.txt"; }
fail() {
  if [[ $strict == true ]]; then
    failures=$((failures + 1))
    echo "FAIL $*" | tee -a "$out/checks.txt"
  else
    echo "note $*" | tee -a "$out/checks.txt"
  fi
}
v() { "$root/tools/vm" --name "$name" "$@"; }
# As root in the guest, and as the person in their session.
guest() { v exec "$1"; }
session() { v exec --user "$1"; }

finish() {
  if grep -q 'agent: answering' < <(v status 2>/dev/null); then
    guest 'journalctl -b -o short-monotonic --no-pager' >"$out/journal-system.txt" 2>&1
  fi
  v screenshot "$out/last.png" >/dev/null 2>&1
  v stop --force >/dev/null 2>&1
  # Only the test VM tools/vm made (.tools-vm), never a VM of the same name.
  if [[ $keep == false && -e $vm_root/$name/.tools-vm ]]; then
    KARCHY_VM_ROOT=$vm_root "$root/bin/karchy-vm" delete "$name" --yes >/dev/null 2>&1
  fi
  echo "vm-smoke: $(grep -c '^ok' "$out/checks.txt") passed, $failures failed; results in $out"
  # exit with no number would keep the status from before the trap.
  ((failures == 0)) && exit 0
  exit 1
}
trap finish EXIT
# A step the rest depends on failed. Before an update (nightly's own start)
# that is noted and the update path is left unchecked.
stop_here() {
  fail "$1"
  [[ $strict == true ]] || echo "note the update from $from can't be checked when $from doesn't start" | tee -a "$out/checks.txt"
  exit 1
}

# Wait for the guest agent, up to $1 seconds.
wait_agent() {
  local until=$((SECONDS + $1))
  until guest true >/dev/null 2>&1; do
    ((SECONDS < until)) || return 1
    sleep 5
  done
}

# The installer's detailed log, from the live ISO: install.log has only the
# steps, this has what each step's commands printed (pacstrap's error).
keep_install_log() {
  guest 'cat /var/log/karchy-install.log' >"$out/karchy-install.log" 2>/dev/null ||
    echo "note the installer's detailed log couldn't be read" | tee -a "$out/checks.txt"
  [[ -s $out/karchy-install.log ]] || return 0
  echo "== the last lines of the installer's detailed log (karchy-install.log):"
  tail -n 40 "$out/karchy-install.log"
}

# The install, unattended, in the live ISO; its log is printed as it grows.
install() {
  local conf=$out/install.conf tree=$root
  if [[ $from == stable ]]; then
    # Stable's own installer and answers, from the tree stable was built from.
    tree=$out/stable-tree
    mkdir -p "$tree"
    git -C "$root" archive repo-stable | tar -x -C "$tree" ||
      stop_here "the tree of repo-stable could not be read (fetch the tags: git fetch --tags --force)"
  fi
  if [[ $update == true ]]; then
    # The published channel from GitHub, signed: its own settings.
    grep -v -e '^KARCHY_REPO_SERVER=' -e '^KARCHY_REPO_SIGLEVEL=' -e '^KARCHY_CHANNEL=' \
      "$tree/tests/vm-install.conf" >"$conf"
    echo "KARCHY_CHANNEL=$from" >>"$conf"
  else
    sed "s|^KARCHY_REPO_SERVER=.*|KARCHY_REPO_SERVER=http://10.0.2.2:$port|" \
      "$root/tests/vm-install.conf" >"$conf"
  fi
  case $conf in
    "$root"/*) ;;
    *) stop_here "the results folder must be inside the checkout, which the guest reads: $out" ;;
  esac
  local in_guest=/root/karchy/${conf#"$root"/} installer=/root/karchy${tree#"$root"}/install/karchy-install

  say "creating $name and booting the Arch ISO"
  v new --force >/dev/null || stop_here "tools/vm new failed"
  v run --iso --headless >/dev/null || stop_here "tools/vm run --iso failed"
  wait_agent 300 || stop_here "the live ISO's guest agent never answered"
  say "installing ($(grep -h '^KARCHY_CHANNEL=' "$conf"))"
  guest "mkdir -p /root/karchy && mount -t 9p -o trans=virtio,version=9p2000.L,ro share /root/karchy &&
    setsid -f bash -c 'KARCHY_UI=plain $installer --config $in_guest >/root/install.log 2>&1; echo \$? >/root/install.status' </dev/null >/dev/null 2>&1" ||
    stop_here "the install did not start"
  local until=$((SECONDS + install_limit * 60)) size=0 status=""
  : >"$out/install.log"
  while :; do
    sleep 20
    guest "tail -c +$((size + 1)) /root/install.log" 2>/dev/null | tee -a "$out/install.log"
    size=$(stat -c %s "$out/install.log")
    status=$(guest 'cat /root/install.status 2>/dev/null' 2>/dev/null)
    [[ -z $status ]] || break
    ((SECONDS < until)) || { keep_install_log; stop_here "the install took longer than $install_limit minutes"; }
  done
  guest "tail -c +$((size + 1)) /root/install.log" 2>/dev/null | tee -a "$out/install.log"
  if [[ $status == 0 ]]; then ok "the install finished"; else keep_install_log; stop_here "the install exited $status"; fi
  v stop >/dev/null
}

# Start the installed machine and unlock its disk.
start() {
  say "starting the installed machine"
  v run --headless >/dev/null || stop_here "tools/vm run failed"
  if v unlock "$password"; then ok "$1: the disk password prompt took the password"; else stop_here "$1: the disk was not unlocked"; fi
  wait_agent 300 || stop_here "$1: the guest agent never answered after the disk was unlocked"
}

# The machine as its person meets it, $1 naming the moment.
check() {
  local at=$1 tag=$2 state failed shell_errors config
  say "checking: $at"
  state=$(guest 'timeout 300 systemctl is-system-running --wait' 2>/dev/null)
  if [[ $state == running ]]; then
    ok "$at: the system is running"
  else
    failed=$(guest 'systemctl --failed --no-legend --plain' 2>/dev/null)
    fail "$at: the system is ${state:-unknown}; failed units: ${failed:-none listed}"
  fi
  local until=$((SECONDS + 300))
  until guest 'pgrep -x Hyprland >/dev/null && pgrep -x quickshell >/dev/null' >/dev/null 2>&1; do
    if ((SECONDS >= until)); then
      fail "$at: Hyprland and the shell are not both running"
      v screenshot "$out/$tag.png" >/dev/null 2>&1
      return
    fi
    sleep 5
  done
  ok "$at: the tester's session runs Hyprland and the shell"
  # The shell answers once its QML has loaded.
  until=$((SECONDS + 120))
  until session 'karchy-shell shell ping' >/dev/null 2>&1; do
    if ((SECONDS >= until)); then
      fail "$at: the shell doesn't answer karchy-shell shell ping"
      break
    fi
    sleep 5
  done
  ((SECONDS >= until)) || ok "$at: the shell answers its IPC"
  state=$(session 'timeout 120 systemctl --user is-system-running --wait' 2>/dev/null)
  if [[ $state == running ]]; then
    ok "$at: the person's services are running"
  else
    failed=$(session 'systemctl --user --failed --no-legend --plain' 2>/dev/null)
    fail "$at: the person's service manager is ${state:-unknown}; failed: ${failed:-none listed}"
  fi
  config=$(session 'hyprctl configerrors' 2>&1)
  if [[ -z ${config//[[:space:]]/} || $config == *"no errors"* ]]; then
    ok "$at: Hyprland reports no config errors"
  else
    fail "$at: Hyprland's config errors: $config"
  fi
  session 'journalctl --user -b -o short-monotonic --no-pager' >"$out/journal-user-$tag.txt" 2>&1
  guest 'journalctl -b -p warning -o short-monotonic --no-pager' >"$out/journal-warnings-$tag.txt" 2>&1
  shell_errors=$(grep -E '(karchy-shell|quickshell)\[[0-9]+\]: +(ERROR|.*(Plugin widget .* failed:|panel plugin .* failed to load|service plugin load failed))' "$out/journal-user-$tag.txt")
  if [[ -z $shell_errors ]]; then
    ok "$at: the shell logged no ERROR"
  else
    fail "$at: the shell logged errors:"$'\n'"$shell_errors"
  fi
  guest 'cat /usr/share/karchy/release; pacman -Q | grep -E "^(karchy|hyprland|quickshell)"' >"$out/release-$tag.txt" 2>&1
  # A moment for the bar's first frame after the checks' own activity.
  sleep 5
  if v screenshot "$out/$tag.png" >/dev/null; then ok "$at: the screen is in $tag.png"; else fail "$at: no screenshot"; fi
}

# nightly as installed, updated to out/repo-dev the way its person would.
update_to_build() {
  say "pointing the machine at this build and updating"
  guest "printf '%s\n' '# karchy release channel (D-61), set by tests/vm-smoke.sh to the build under test' \
      '# channel=$from' 'Server = http://10.0.2.2:$port/repo-dev' >/etc/pacman.d/karchy-server &&
    sed -i '/^\[karchy\]/,/^\[/ s/^SigLevel = .*/SigLevel = Optional TrustAll/' /etc/pacman.conf &&
    rm -f /var/lib/pacman/sync/karchy.db.sig /var/lib/pacman/sync/karchy.files.sig &&
    printf '%s\n' 'Defaults:tester !authenticate' >/etc/sudoers.d/zz-vm-smoke && chmod 440 /etc/sudoers.d/zz-vm-smoke" ||
    stop_here "the machine could not be pointed at the build"
  guest 'cat /usr/share/karchy/release' >"$out/release-before-update.txt" 2>&1
  local status
  session 'karchy update -y' >"$out/update.log" 2>&1
  status=$?
  if ((status == 0)); then
    ok "karchy update finished"
  else
    # What follows would look at nightly as it was.
    fail "karchy update exited $status (update.log)"
    guest 'rm -f /etc/sudoers.d/zz-vm-smoke' >/dev/null
    say "restarting after the update"
    v stop >/dev/null
    return
  fi
  if grep -q "^COMMIT=$(git -C "$root" rev-parse --short=12 HEAD)" <(guest 'cat /usr/share/karchy/release' 2>/dev/null); then
    ok "the machine runs the build's karchy"
  else
    fail "the machine doesn't run the build's karchy: $(guest 'cat /usr/share/karchy/release' 2>&1 | tr '\n' ' ')"
  fi
  local pacnew
  pacnew=$(guest "find /etc -name '*.pacnew' 2>/dev/null")
  if [[ -z $pacnew ]]; then ok "the update left no .pacnew in /etc"; else fail "the update left .pacnew files: $pacnew"; fi
  local pending
  pending=$(session 'karchy-migrate status' 2>&1 | grep -v -E '^done ' || true)
  if [[ -z $pending ]]; then ok "every migration has run"; else fail "migrations not done: $pending"; fi
  session 'karchy update -y' >"$out/update-again.log" 2>&1
  status=$?
  if ((status == 0)) && grep -q 'Everything is up to date' "$out/update-again.log" &&
    ! grep -qE '^ *(done|failed) ' "$out/update-again.log"; then
    ok "a second karchy update finds nothing to do and runs no migration"
  else
    fail "a second karchy update did more (exit $status, update-again.log)"
  fi
  guest 'rm -f /etc/sudoers.d/zz-vm-smoke' >/dev/null
  say "restarting after the update"
  v stop >/dev/null
}

if [[ $update == true ]]; then
  install
  strict=false
  start "$from as published"
  check "$from as published" "$from"
  strict=true
  update_to_build
  start "after the update"
  check "after karchy update to this build" updated
else
  install
  start "the first start"
  check "the first start" first-start
fi
