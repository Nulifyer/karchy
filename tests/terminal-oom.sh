#!/bin/bash
# A terminal outlives a process in it that runs out of memory: when the
# kernel's out-of-memory killer takes one process, systemd's default for the
# unit (OOMPolicy=stop) ends everything else in it. karchy's terminal
# launchers start their unit with OOMPolicy=continue, and foot's server, which
# holds every foot window's shell, has it as a drop-in.
#
# The launchers run for real against stand-ins for setsid, uwsm-app and the
# commands they ask; what reaches uwsm-app is compared. Where systemd-analyze
# is installed, the drop-in is read as systemd reads it, over a unit shaped
# like foot's own.
# Usage: tests/terminal-oom.sh [checkout]   (default: this checkout)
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
mkdir -p "$work"/{bin,run,home}
export PATH="$work/bin:$root/bin:/usr/bin:/bin" KARCHY_PATH=$root HOME=$work/home XDG_RUNTIME_DIR=$work/run
unset HYPRLAND_INSTANCE_SIGNATURE

stub() { cat >"$work/bin/$1" && chmod 755 "$work/bin/$1"; }
stub setsid <<'STUB'
#!/bin/bash
exec "$@"
STUB
# uwsm-app: its own options up to "--", then the program and its first words.
stub uwsm-app <<STUB
#!/bin/bash
options=()
while ((\$# > 0)) && [[ \$1 != "--" ]]; do options+=("\$1"); shift; done
shift
printf '%s | %s\n' "\${options[*]}" "\$1 \$2" >"$work/launched"
STUB
stub karchy-cmd-terminal-cwd <<'STUB'
#!/bin/bash
echo /somewhere
STUB
: >"$work/bin/karchy-restart-gum"

launched() {
  rm -f "$work/launched"
  "$@" >/dev/null 2>&1
  cat "$work/launched" 2>/dev/null
}

check "a terminal's unit keeps running when one process in it runs out of memory" \
  "-p OOMPolicy=continue | xdg-terminal-exec --dir=/somewhere" "$(launched karchy-launch-terminal)"
check "…so does a program opened in a terminal" \
  "-p OOMPolicy=continue | xdg-terminal-exec --app-id=org.karchy.btop" "$(launched karchy-launch-tui btop)"
check "…and a command in karchy's floating terminal" \
  "-p OOMPolicy=continue | xdg-terminal-exec --app-id=org.karchy.terminal" \
  "$(launched karchy-launch-floating-terminal-with-presentation "echo hello")"

# foot's server: the drop-in, where the package puts it beside the unit.
dropin=default/systemd/user/foot-server.service.d/10-karchy-oom.conf
check "foot's server has the drop-in" \
  "OOMPolicy=continue" "$(sed -n '/^\[Service\]/,$p' "$root/$dropin" | grep -v '^\[' | grep -v '^#')"
if command -v systemd-analyze >/dev/null; then
  units=$work/units
  mkdir -p "$units/foot-server.service.d"
  printf '[Service]\nExecStart=/usr/bin/true --server=3\n' >"$units/foot-server.service"
  cp "$root/$dropin" "$units/foot-server.service.d/"
  check "systemd reads the drop-in without a complaint" "" \
    "$(SYSTEMD_UNIT_PATH=$units systemd-analyze --user verify --man=no "$units/foot-server.service" 2>&1 | grep -i 'oom')"
fi

exit $fails
