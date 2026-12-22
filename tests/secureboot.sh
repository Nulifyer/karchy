#!/bin/bash
# karchy-secureboot against stand-in firmware variables and stand-in sudo,
# sbctl, pacman and limine-update, in a temporary folder (nothing touches the
# real firmware): the status word for each state, including "restart" once
# keys are enrolled; a cancelled password (130) changes nothing; a setup that
# fails before enrolling never enrolls and says the computer boots as before;
# setup and enroll that work enroll with Microsoft's keys and mark a restart;
# a failed enroll says so and marks nothing; outside Setup Mode setup changes
# nothing.
# Usage: tests/secureboot.sh [checkout]
root=${1:-$(cd "$(dirname "$0")/.." && pwd)}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
fails=0

guid=8be4df61-93ca-11d2-aa0d-00e098032b8c
efi=$tmp/efivars
cmd=$tmp/karchy-secureboot
sed -e "s|^EFIVARS=.*|EFIVARS=$efi|" \
  -e "s|^LIMINE_DEFAULTS=.*|LIMINE_DEFAULTS=$tmp/limine|" \
  -e "s|^ENROLLED=.*|ENROLLED=$tmp/run/karchy/secureboot-enrolled|" \
  -e "s|^INSTALL_CONF=.*|INSTALL_CONF=$tmp/install.conf|" \
  -e "s|/usr/lib/fwupd/efi/|$tmp/fwupd/|g" \
  -e "s|^LIMINE_BINARIES=.*|LIMINE_BINARIES=($tmp/limine_x64.efi $tmp/BOOTX64.EFI)|" \
  "$root/bin/karchy-secureboot" >"$cmd"
chmod +x "$cmd"

# Stand-ins: each logs its arguments; FAIL names the one that fails.
mkdir -p "$tmp/bin"
cat >"$tmp/bin/sudo" <<'EOF'
#!/bin/bash
if [[ $1 == -v ]]; then [[ ${CANCEL:-} != yes ]]; exit; fi
exec "$@"
EOF
for tool in sbctl pacman limine-update chattr; do
  cat >"$tmp/bin/$tool" <<EOF
#!/bin/bash
echo "$tool \$*" >>"$tmp/log"
[[ \${FAIL:-} == "$tool \${1:-}" || \${FAIL:-} == "$tool" ]] && { echo "$tool failed" >&2; exit 1; }
[[ $tool == sbctl && \$1 == verify ]] && echo "\$2 is signed"
exit 0
EOF
done
chmod +x "$tmp/bin/"*
export PATH="$tmp/bin:$root/bin:$PATH"

# One byte after the four attribute bytes, as efivarfs shows a variable.
var() { printf '\x07\x00\x00\x00%b' "\\x0$2" >"$efi/$1-$guid"; }
firmware() { # <setup mode> <secure boot>
  rm -rf "$efi" "${tmp:?}/log" "${tmp:?}/run"
  mkdir -p "$efi"
  var SetupMode "$1"
  var SecureBoot "$2"
  printf 'ENABLE_LIMINE_FALLBACK=yes\n' >"$tmp/limine"
  : >"$tmp/install.conf"
}

check() { # <what> <condition...>
  local what=$1
  shift
  if "$@"; then echo "ok   $what"; else echo "FAIL $what"; fails=1; fi
}
status_is() { [[ $("$cmd" status) == "$1" ]]; }
logged() { grep -qx -- "$1" "$tmp/log" 2>/dev/null; }
marked() { [[ -e $tmp/run/karchy/secureboot-enrolled ]]; }

rm -rf "$efi"
check "no efivars: unsupported" status_is unsupported
firmware 1 0
check "Setup Mode, never set up: ready" status_is ready
echo KARCHY_SECUREBOOT=yes >"$tmp/install.conf"
check "Setup Mode after karchy set it up: cleared" status_is cleared
firmware 0 1
check "Secure Boot on: on" status_is on
firmware 0 0
check "off outside Setup Mode: off" status_is off

# A cancelled password: nothing runs, nothing changes.
firmware 1 0
CANCEL=yes "$cmd" setup >/dev/null 2>&1
code=$?
check "setup, password cancelled: exit 130" [ "$code" = 130 ]
check "setup, password cancelled: nothing ran" [ ! -e "$tmp/log" ]
check "setup, password cancelled: limine defaults unchanged" grep -qx ENABLE_LIMINE_FALLBACK=yes "$tmp/limine"
CANCEL=yes "$cmd" enroll >/dev/null 2>&1
code=$?
check "enroll, password cancelled: exit 130" [ "$code" = 130 ]
check "enroll, password cancelled: nothing ran" [ ! -e "$tmp/log" ]

# A setup that fails before enrolling never enrolls.
firmware 1 0
out=$(FAIL=limine-update "$cmd" setup 2>&1)
code=$?
check "setup, limine-update fails: exit 1" [ "$code" = 1 ]
check "setup, limine-update fails: no keys enrolled" bash -c "! grep -q 'enroll-keys' '$tmp/log'"
check "setup, limine-update fails: says it boots as before" grep -q "boots as before" <<<"$out"
check "setup, limine-update fails: no restart marked" bash -c "[[ ! -e '$tmp/run/karchy/secureboot-enrolled' ]]"
check "setup, limine-update fails: still ready" status_is ready

# A setup that works.
firmware 1 0
"$cmd" setup >/dev/null 2>&1
code=$?
check "setup: exit 0" [ "$code" = 0 ]
check "setup: enrolls with Microsoft's keys" logged "sbctl enroll-keys --microsoft"
check "setup: records it for the sign-in check" grep -qx KARCHY_SECUREBOOT=yes "$tmp/install.conf"
check "setup: marks a restart" marked
var SetupMode 0
check "keys enrolled, not restarted: restart" status_is restart
var SecureBoot 1
check "after the restart: on" status_is on

# Enroll after a firmware reset.
firmware 1 0
echo KARCHY_SECUREBOOT=yes >"$tmp/install.conf"
out=$(FAIL="sbctl enroll-keys" "$cmd" enroll 2>&1)
code=$?
check "enroll fails: exit 1" [ "$code" = 1 ]
check "enroll fails: says so" grep -q "The keys were not enrolled" <<<"$out"
check "enroll fails: no restart marked" bash -c "[[ ! -e '$tmp/run/karchy/secureboot-enrolled' ]]"
check "enroll fails: still cleared" status_is cleared
"$cmd" enroll >/dev/null 2>&1
code=$?
check "enroll: exit 0" [ "$code" = 0 ]
check "enroll: marks a restart" marked
var SetupMode 0
check "enrolled again, not restarted: restart" status_is restart

# Outside Setup Mode, setup changes nothing and asks for no password.
firmware 0 0
out=$(CANCEL=yes "$cmd" setup 2>&1)
code=$?
check "setup outside Setup Mode: exit 1" [ "$code" = 1 ]
check "setup outside Setup Mode: nothing changed" grep -q "Nothing was changed" <<<"$out"
check "setup outside Setup Mode: limine defaults unchanged" grep -qx ENABLE_LIMINE_FALLBACK=yes "$tmp/limine"

exit $fails
