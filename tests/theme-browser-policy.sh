#!/bin/bash
# The theme's browser colour (D-201): an administrator's theme change writes
# the machine-wide policy, a standard user's skips it and asks for nothing.
# Stand-ins for id, ps and the root writer; policy folders in a temporary dir.
# Usage: tests/theme-browser-policy.sh [checkout]   (default: this checkout)
root=${1:-$(cd "$(dirname "$0")/.." && pwd)}
fails=0
ok() { echo "ok   $1"; }
bad() { echo "FAIL $1"; fails=1; }

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/bin" "$work/policies" "$work/home"
export KARCHY_PATH=$root HOME=$work/home LOG=$work/log KARCHY_BROWSER_POLICY_DIRS=$work/policies
export PATH="$work/bin:$root/bin:$PATH"
cat >"$work/bin/id" <<'STUB'
#!/bin/bash
[[ $* == "-nG" ]] && { echo "$GROUPS_OF"; exit 0; }
exec /usr/bin/id "$@"
STUB
cat >"$work/bin/karchy-theme-set-browser-policy" <<'STUB'
#!/bin/bash
echo "policy $*" >>"$LOG"
STUB
# No browser is running here, so none is told to read the policy again.
printf '#!/bin/bash\n' >"$work/bin/ps"
chmod +x "$work/bin"/*

if ((EUID == 0)); then
  echo "skip: run as a user, not root"
  exit 0
fi

: >"$LOG"
GROUPS_OF="kid users" timeout 20 "$root/bin/karchy-theme-set-browser" </dev/null
status=$?
[[ $status == 0 ]] && ok "standard user: succeeds" || bad "standard user: exit $status"
[[ ! -s $LOG ]] && ok "standard user: no policy write, so no password" || bad "standard user: wrote [$(<"$LOG")]"

: >"$LOG"
GROUPS_OF="tester wheel users" timeout 20 "$root/bin/karchy-theme-set-browser" </dev/null
[[ $(<"$LOG") == policy* ]] && ok "administrator: the policy is written" || bad "administrator: wrote [$(<"$LOG")]"
exit "$fails"
