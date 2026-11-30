#!/bin/bash
# The login screen's sessions open as Wayland sessions (D-205): karchy-login
# sets XDG_SESSION_TYPE=wayland with pam_env before system-local-login's
# pam_systemd reads it, so logind makes the desktop the person's main session
# ("Display") even when a text console was signed in first, and polkit finds
# the shell's password prompt from the desktop.
#
# The file's order and packaging are read; the session lines above the
# include then run through the real Linux-PAM (libpam and pam_env) in a user
# namespace, where a made-up /etc/pam.d holds them. pam_systemd and logind
# themselves are tested in a VM (D-205's evidence). The PAM run is skipped
# where the kernel doesn't allow such a namespace.
# Usage: tests/login-session-type.sh [repo root]
set -uo pipefail
root=$(realpath "${1:-.}")
pam=$root/system/pam.d/karchy-login
conf=$root/system/pam.d/login-session.conf
pkgbuild=$root/packaging/pkgbuilds/karchy-settings/PKGBUILD
pass=0 failures=0
check() { if [[ $2 == "$3" ]]; then pass=$((pass + 1)); else failures=$((failures + 1)); echo "FAIL: $1: got [$2] want [$3]"; fi; }

# The session lines, in order, with spaces squeezed.
session=$(grep -E '^[[:space:]]*-?session' "$pam" | tr -s ' \t' ' ')
env_line=$(grep -n 'pam_env.so' <<<"$session" | head -n 1)
include_line=$(grep -n 'include system-local-login' <<<"$session" | head -n 1)
check "pam_env is in the session stack" "$([[ -n $env_line ]] && echo yes)" yes
before=no; [[ -n $env_line && -n $include_line ]] && ((${env_line%%:*} < ${include_line%%:*})) && before=yes
check "pam_env comes before system-local-login (pam_systemd)" "$before" yes
check "pam_env can't stop a login" "$(cut -d' ' -f2 <<<"${env_line#*:}")" optional
path=$(grep -o 'conffile=[^ ]*' <<<"$env_line"); path=${path#conffile=}
check "pam_env's file is /usr/lib/karchy/login-session.conf" "$path" /usr/lib/karchy/login-session.conf
check "karchy-settings installs that file" \
  "$(grep -c "pam.d/login-session.conf \"\$pkgdir$path\"" "$pkgbuild")" 1

if ! unshare -r -m true 2>/dev/null; then
  echo "login-session-type: no user namespaces here; the PAM run is skipped"
elif ! python3 -c 'import ctypes.util, sys; sys.exit(0 if ctypes.util.find_library("pam") else 1)'; then
  echo "login-session-type: no libpam here; the PAM run is skipped"
else
  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' EXIT
  mkdir "$tmp/pam.d"
  # The session lines above the include, reading the checkout's file.
  sed -n "1,$((${include_line%%:*} - 1))p" <<<"$session" |
    sed "s|conffile=[^ ]*|conffile=$conf|" >"$tmp/pam.d/karchy-login-test"
  cat >"$tmp/open.py" <<'EOF'
import ctypes, ctypes.util, sys
pam = ctypes.CDLL(ctypes.util.find_library("pam"))
CONV = ctypes.CFUNCTYPE(ctypes.c_int, ctypes.c_int, ctypes.c_void_p, ctypes.c_void_p, ctypes.c_void_p)
class Conv(ctypes.Structure):
    _fields_ = [("conv", CONV), ("appdata", ctypes.c_void_p)]
conv = Conv(CONV(lambda *a: 19), None)  # PAM_CONV_ERR: nothing may ask
handle = ctypes.c_void_p()
pam.pam_getenv.restype = ctypes.c_char_p
if pam.pam_start(b"karchy-login-test", sys.argv[1].encode(), ctypes.byref(conv), ctypes.byref(handle)) != 0:
    sys.exit("pam_start failed")
result = pam.pam_open_session(handle, 0)
value = pam.pam_getenv(handle, b"XDG_SESSION_TYPE")
print(result, (value or b"").decode())
pam.pam_end(handle, 0)
EOF
  # shellcheck disable=SC2016 # the quoted script is for the inner shell
  out=$(unshare -r -m bash -c 'mount --bind "$1" /etc/pam.d && python3 -I "$2" "$(id -un)"' _ "$tmp/pam.d" "$tmp/open.py" 2>&1)
  check "pam_open_session sets XDG_SESSION_TYPE" "$out" "0 wayland"
fi

echo "login-session-type: $pass passed, $failures failed"
((failures == 0))
