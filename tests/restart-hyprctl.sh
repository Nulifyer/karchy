#!/bin/bash
# karchy-restart-hyprctl with a stand-in hyprctl and a made-up /proc and
# runtime folder: the session's own Hyprland is reloaded, the running one from
# outside the session, and none is not a failure. A reload that is part of an
# update (karchy-theme-refresh as a migration runs it, karchy-reload-desktop)
# leaves a Hyprland alone whose binary the update replaced, so
# karchy-hyprland-reload-guard's settings stay in effect until the session
# starts again; every other caller still reloads it.
# Usage: tests/restart-hyprctl.sh [repo root]
set -uo pipefail
root=$(realpath "${1:-.}")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
pass=0 failures=0
check() { if [[ $2 == "$3" ]]; then pass=$((pass + 1)); else failures=$((failures + 1)); echo "FAIL: $1: got [$2] want [$3]"; fi; }

log=$tmp/log
mkdir -p "$tmp/bin" "$tmp/empty"
cat >"$tmp/bin/hyprctl" <<'FAKE'
#!/bin/bash
if [[ $1 == "-j" && $2 == "instances" ]]; then
  printf '%s\n' "${HYPRCTL_INSTANCES:-[]}"
  exit "${HYPRCTL_EXIT:-0}"
fi
printf 'hyprctl %s\n' "$*" >>"$FAKE_LOG"
exit "${HYPRCTL_EXIT:-0}"
FAKE
cat >"$tmp/bin/karchy-theme-set" <<'FAKE'
#!/bin/bash
printf 'karchy-theme-set wait=%s skip=%s %s\n' "${KARCHY_THEME_WAIT:-}" "${KARCHY_RELOAD_SKIP_REPLACED:-}" "$1" >>"$FAKE_LOG"
FAKE
chmod +x "$tmp/bin/hyprctl" "$tmp/bin/karchy-theme-set"

# One Hyprland the update replaced under the session (4101), one it did not.
old=deadbeef_1000_1 new=cafebabe_2000_2
mkdir -p "$tmp/proc/4101" "$tmp/proc/4202" "$tmp/run/hypr/$old" "$tmp/run/hypr/$new"
ln -s "/usr/bin/Hyprland (deleted)" "$tmp/proc/4101/exe"
ln -s /usr/bin/Hyprland "$tmp/proc/4202/exe"
printf '4101\nwayland-1\n' >"$tmp/run/hypr/$old/hyprland.lock"
printf '4202\nwayland-2\n' >"$tmp/run/hypr/$new/hyprland.lock"
both="[{\"instance\":\"$old\",\"pid\":4101},{\"instance\":\"$new\",\"pid\":4202}]"
other="[{\"instance\":\"$new\",\"pid\":4202},{\"instance\":\"$old\",\"pid\":4101}]"

# reload [NAME=value ...]: what hyprctl was asked, with that environment.
reload() {
  : >"$log"
  env -u KARCHY_RELOAD_SKIP_REPLACED -u HYPRLAND_INSTANCE_SIGNATURE \
    PATH="$tmp/bin:$root/bin:$PATH" FAKE_LOG="$log" XDG_RUNTIME_DIR="$tmp/run" \
    KARCHY_RESTART_HYPRCTL_PROC_ROOT="$tmp/proc" "$@" "$root/bin/karchy-restart-hyprctl"
  status=$?
  cat "$log"
}

check "in the session: its own Hyprland" "$(reload HYPRLAND_INSTANCE_SIGNATURE=$new)" "hyprctl reload"
check "outside it: the running one" "$(reload)" "hyprctl --instance 0 reload"
reload HYPRCTL_EXIT=1 >/dev/null
check "no Hyprland running is not a failure" "$status" "0"
check "a replaced Hyprland is still reloaded for a monitor, the lid, a toggle" \
  "$(reload HYPRLAND_INSTANCE_SIGNATURE=$old)" "hyprctl reload"

check "during an update: a Hyprland the update left alone is reloaded" \
  "$(reload KARCHY_RELOAD_SKIP_REPLACED=1 HYPRLAND_INSTANCE_SIGNATURE=$new)" "hyprctl reload"
check "during an update: one it replaced is not" \
  "$(reload KARCHY_RELOAD_SKIP_REPLACED=1 HYPRLAND_INSTANCE_SIGNATURE=$old)" ""
check "during an update: one with no readable lock file is reloaded" \
  "$(reload KARCHY_RELOAD_SKIP_REPLACED=1 HYPRLAND_INSTANCE_SIGNATURE=abc_1_1)" "hyprctl reload"
check "during an update, outside the session: the replaced one is not reloaded" \
  "$(reload KARCHY_RELOAD_SKIP_REPLACED=1 HYPRCTL_INSTANCES="$both")" ""
check "during an update, outside the session: the one looked at is the one reloaded" \
  "$(reload KARCHY_RELOAD_SKIP_REPLACED=1 HYPRCTL_INSTANCES="$other")" "hyprctl --instance $new reload"
check "during an update, outside the session: none running, none reloaded" \
  "$(reload KARCHY_RELOAD_SKIP_REPLACED=1)" ""

# The update's own two reloads ask for it.
mkdir -p "$tmp/home/.local/state/karchy/current"
echo nulifyer >"$tmp/home/.local/state/karchy/current/theme.name"
: >"$log"
HOME=$tmp/home PATH="$tmp/bin:$root/bin:$PATH" FAKE_LOG=$log "$root/bin/karchy-theme-refresh"
check "karchy-theme-refresh asks for it" "$(cat "$log")" "karchy-theme-set wait=1 skip=1 nulifyer"
: >"$log"
PATH="$tmp/bin:$root/bin:$PATH" FAKE_LOG=$log XDG_RUNTIME_DIR=$tmp/run KARCHY_RESTART_HYPRCTL_PROC_ROOT=$tmp/proc \
  HYPRLAND_INSTANCE_SIGNATURE=$old "$root/bin/karchy-reload-desktop"
check "karchy-reload-desktop leaves a replaced Hyprland's configuration, and restarts the shell" \
  "$(cat "$log")" "hyprctl dispatch hl.dsp.exec_cmd(\"karchy-restart-shell\")"
: >"$log"
PATH="$tmp/bin:$root/bin:$PATH" FAKE_LOG=$log XDG_RUNTIME_DIR=$tmp/run KARCHY_RESTART_HYPRCTL_PROC_ROOT=$tmp/proc \
  HYPRLAND_INSTANCE_SIGNATURE=$new "$root/bin/karchy-reload-desktop"
check "karchy-reload-desktop reloads one the update left alone" \
  "$(head -1 "$log")" "hyprctl reload"

echo "restart-hyprctl: $pass passed, $failures failed"
((failures == 0))
