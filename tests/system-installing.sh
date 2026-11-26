#!/bin/bash
# karchy-system-installing (D-194): what the power menu and karchy update
# read as "installing now", from logind's block inhibitors and pacman.
# Stand-ins for systemd-inhibit and pgrep; pacman's lock is only read where
# it is (a machine with /var/lib/pacman/db.lck present skips those checks).
# Usage: tests/system-installing.sh [checkout]   (default: this checkout)
root=${1:-$(cd "$(dirname "$0")/.." && pwd)}
fails=0
ok() { echo "ok   $1"; }
bad() { echo "FAIL $1"; fails=1; }
expect() {
  local name=$1 want=$2 got
  got=$(PATH="$stubs:$PATH" "$root/bin/karchy-system-installing" "${@:3}" 2>&1)
  if [[ $got == "$want" ]]; then ok "$name"; else bad "$name: got [$got], want [$want]"; fi
}

stubs=$(mktemp -d)
trap 'rm -rf "$stubs"' EXIT
cat >"$stubs/systemd-inhibit" <<'STUB'
#!/bin/bash
[[ $* == "--list --json=short --mode=block" ]] || { echo "unexpected: $*" >&2; exit 1; }
cat "$INHIBITORS"
STUB
printf '#!/bin/bash\nexit 1\n' >"$stubs/pgrep"
chmod +x "$stubs"/*
export INHIBITORS="$stubs/inhibitors.json"

echo '[]' >"$INHIBITORS"
expect "nothing installing: no line" "" list
PATH="$stubs:$PATH" "$root/bin/karchy-system-installing" list >/dev/null && bad "nothing installing: exit 0" || ok "nothing installing: exit 1"

cat >"$INHIBITORS" <<'JSON'
[{"who":"karchy","uid":1000,"pid":11,"what":"shutdown:sleep","why":"Installing updates","mode":"block"},
 {"who":"karchy","uid":0,"pid":12,"what":"shutdown:sleep","why":"Installing apps","mode":"block"},
 {"who":"Karchy","uid":1000,"pid":13,"what":"sleep:idle:handle-lid-switch","why":"Shutdown in progress","mode":"block"},
 {"who":"Brasero","uid":1000,"pid":14,"what":"shutdown:sleep","why":"Burning a disc","mode":"block"},
 {"who":"karchy","uid":1000,"pid":15,"what":"shutdown:sleep","why":"Installing updates","mode":"block"}]
JSON
expect "karchy's installs, another program's by name, no sleep-only lock, no repeats" \
  $'Installing updates\nInstalling apps\nBrasero: Burning a disc' list
expect "--packages leaves another program's out" $'Installing updates\nInstalling apps' list --packages
expect "a bad verb" "Usage: karchy-system-installing [list [--packages] | wait [--packages] | hold <reason>]" frob

if [[ ! -e /var/lib/pacman/db.lck ]]; then
  echo '[]' >"$INHIBITORS"
  printf '#!/bin/bash\necho 4242\n' >"$stubs/pgrep"
  expect "pacman without its lock file is not an install" "" list
else
  echo "skip pacman checks: /var/lib/pacman/db.lck is present here"
fi
exit "$fails"
