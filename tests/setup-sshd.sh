#!/bin/bash
# karchy-setup-security-sshd takes keys only from where it was told to: a
# GitHub username that is not one (a slash, a dot, a question mark) is refused
# before anything is installed or fetched, a key is one line and is written as
# one line, and authorized_keys is private from the moment it exists. The
# script runs for real in a scratch home, with stand-ins for sudo, pacman and
# the fetch; the keys are real ones made here.
# Needs ssh-keygen.
# Usage: tests/setup-sshd.sh [checkout]   (default: this checkout)
root=${1:-$(cd "$(dirname "$0")/.." && pwd)}
fails=0
ok() { echo "ok   $1"; }
bad() { echo "FAIL $1"; fails=1; }
check() {
  local name=$1 want=$2 got=$3
  if [[ $got == "$want" ]]; then ok "$name"; else bad "$name: got [$got], want [$want]"; fi
}

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export HOME=$work/home STATE=$work/state KARCHY_PATH=$root USER=tester
export PATH="$work/bin:$root/bin:/usr/bin:/bin" LANG=C.UTF-8 LC_ALL=C.UTF-8 LANGUAGE=en
mkdir -p "$work/bin" "$STATE" "$HOME"
umask 022

stub() { cat >"$work/bin/$1" && chmod 755 "$work/bin/$1"; }
# sudo's commands are kept, not run; sshd -T answers as a hardened server does.
stub sudo <<'STUB'
#!/bin/bash
echo "sudo $*" >>"$STATE/log"
case "$1 ${2:-}" in
  "sshd -T") printf 'passwordauthentication no\nkbdinteractiveauthentication no\n' ;;
  "install "*) cat >/dev/null ;;
esac
exit 0
STUB
stub karchy-pkg-add <<'STUB'
#!/bin/bash
echo "pkg-add $*" >>"$STATE/log"
STUB
# GitHub's answer is $STATE/keys, as it is.
stub curl <<'STUB'
#!/bin/bash
echo "curl ${*: -1}" >>"$STATE/log"
cat "$STATE/keys"
STUB
stub karchy-gum <<'STUB'
#!/bin/bash
echo "gum $*" >>"$STATE/log"
exit 1
STUB

ssh-keygen -q -t ed25519 -N '' -C one -f "$work/one"
ssh-keygen -q -t ed25519 -N '' -C two -f "$work/two"
one=$(<"$work/one.pub") two=$(<"$work/two.pub")
keys=$HOME/.ssh/authorized_keys

fresh() {
  rm -rf "$HOME/.ssh"
  : >"$STATE/log"
}
calls() { grep -c "^$1" "$STATE/log"; }

# --- a GitHub username ---
for name in a/b ../x 'a?b' a.keys a- 'a b' "$(printf 'a%.0s' {1..40})"; do
  fresh
  out=$(karchy-setup-security-sshd --gh-keys "$name" 2>&1); status=$?
  check "the username [$name] is refused" "2 Not a GitHub username: $name" "$status $out"
  check "the username [$name]: nothing installed, fetched or changed" "" "$(cat "$STATE/log")"
done

fresh
out=$(karchy-setup-security-sshd --gh-keys=a/b 2>&1); status=$?
check "--gh-keys=<name> is checked the same" "2 Not a GitHub username: a/b" "$status $out"

# --- keys from GitHub: a Windows line end, a line that is no key ---
fresh
printf '%s\r\nnot a key\n%s\n' "$one" "$two" >"$STATE/keys"
karchy-setup-security-sshd --gh-keys good-user >/dev/null 2>&1; status=$?
check "keys from GitHub: exit 0" 0 "$status"
check "keys from GitHub: fetched from the user's own page" 1 "$(calls "curl https://github.com/good-user.keys")"
check "keys from GitHub: each valid key, a line each, nothing else" "$one"$'\n'"$two" "$(cat "$keys")"
check "keys from GitHub: authorized_keys is the person's alone" 600 "$(stat -c %a "$keys")"
check "keys from GitHub: so is its folder" 700 "$(stat -c %a "$HOME/.ssh")"

karchy-setup-security-sshd --key="$one" >/dev/null 2>&1
check "a key already there is not added twice" 2 "$(wc -l <"$keys")"

fresh
printf 'not a key\n' >"$STATE/keys"
karchy-setup-security-sshd --gh-keys good-user >/dev/null 2>&1; status=$?
check "no valid key from GitHub: exit 1" 1 "$status"
check "no valid key from GitHub: the server is not started" 0 "$(calls "sudo systemctl")"

# --- a pasted key ---
fresh
karchy-setup-security-sshd --key="$one"$'\n'"$two" >/dev/null 2>&1; status=$?
check "two lines given as one key: exit 1" 1 "$status"
check "two lines given as one key: nothing authorized" no "$([[ -s $keys ]] && echo yes || echo no)"
check "two lines given as one key: the server is not started" 0 "$(calls "sudo systemctl")"

fresh
karchy-setup-security-sshd --key="$two"$'\r' >/dev/null 2>&1; status=$?
check "a key pasted with a Windows line end: exit 0" 0 "$status"
check "a key pasted with a Windows line end: written without it" "$two" "$(cat "$keys")"

(( fails == 0 )) && echo "setup-sshd: all as expected"
exit "$fails"
