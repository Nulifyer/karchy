#!/bin/bash
# What karchy update prints before it asks (its summary, every package, and
# what changed since the Updates window checked), from the script's own
# functions on a made-up update, in English: the words come from en/cli.json
# through karchy-i18n, so this pins them.
# Usage: tests/update-summary.sh [repo root]
set -uo pipefail
root=$(realpath "${1:-.}")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
pass=0 failures=0
check() { if [[ $2 == "$3" ]]; then pass=$((pass + 1)); else failures=$((failures + 1)); printf 'FAIL: %s:\n--- got\n%s\n--- want\n%s\n' "$1" "$2" "$3"; fi; }
export KARCHY_PATH=$root XDG_CONFIG_HOME=$tmp/config PATH=$root/bin:$PATH

# The functions, as karchy-update defines them, without running it.
fns=$(awk '/^(say|step|note|good|warn|fail|friendly|is_karchy|show_summary|show_details|plan_lines|plan_difference|late_lines)\(\) \{/,/^}/' "$root/bin/karchy-update")
eval "$fns"
bold="" dim="" reset="" blue="" yellow="" green="" red=""
is_karchy() { [[ $1 == karchy-* ]]; }
restart_pattern='^(linux|linux-[a-z0-9-]+|nvidia.*|mesa|systemd|glibc)$'

latest="" before=0.1.4 karchy_count=2 system=3 needs_restart=true size="512.0 MiB" held_line=""
apps=($'Firefox\t140.0-1\t141.0-1')
declare -A notable=([Linux kernel]=1 [NVIDIA driver]=1)
retire_remove=(thunar) retire_keep=(mousepad)
check "summary" "$(show_summary)" "
      karchy: 2 packages updated

      Apps
        Firefox                      140.0-1 → 141.0-1

      System  3 system components, including Linux kernel, NVIDIA driver

      Removed by karchy  thunar (no longer part of karchy)

      Kept  mousepad (no longer part of karchy, but you installed it yourself)

      512.0 MiB to download
      ↻ A restart finishes this update."
karchy_count=1 latest="" apps=() system=1 notable=() retire_remove=() retire_keep=() size="" needs_restart=false
check "one of each" "$(show_summary)" "
      karchy: 1 package updated

      System  1 system component"

changes=$'linux\t6.18.1-1\t6.18.0-1\nkarchy-shell\t0.1.5-1\t0.1.4-1\nnewlib\t1.0-1\t'
check "every package" "$(show_details)" "
      Every package
      ↻ linux                        6.18.0-1 → 6.18.1-1
      k karchy-shell                 0.1.4-1 → 0.1.5-1
        newlib                       new → 1.0-1

      k karchy   ↻ needs a restart"
check "friendly names" "$(for p in linux-firmware linux nvidia-open mesa intel-ucode systemd glibc hyprland zsh; do friendly "$p"; done | paste -sd'|' -)" \
  "Device firmware|Linux kernel|NVIDIA driver|Graphics drivers (Mesa)|CPU microcode|systemd|C library (glibc)|Hyprland|zsh"

saved_plan=$tmp/plan.json confirmed=2026-12-04T10:00:00Z
echo '{"checked":"2026-12-04T10:00:00Z","changes":[{"name":"linux","new":"6.18.1-1"},{"name":"old","new":"2-1"},{"name":"zsh","new":"5.9-1"}],"retired":{"remove":[]}}' >"$saved_plan"
changes=$'linux\t6.18.2-1\t6.18.0-1\nzsh\t5.9-1\t5.8-1\nfresh\t1-1\t'
retire_remove=(gone)
check "what changed since the check" "$(plan_difference)" "New since the check: fresh 1-1
New since the check: gone (removed)
linux: now 6.18.2-1 (the check found 6.18.1-1)
No longer part of the update: old"
confirmed=2026-12-04T11:00:00Z
check "a list that is gone" "$(plan_difference)" "The list the Updates window showed is gone; here is the list as it is now."

# What pacman installs that the check didn't find, once the lists are read
# again after the password: new packages and newer versions, nothing else.
plan=$'linux\t6.18.1-1\t1000\nzsh\t5.9-1\t10\ngone\t1-1\t5'
now_plan=$'linux\t6.18.2-1\nzsh\t5.9-1\nfresh\t1-1'
check "published since the check" "$(late_lines)" "New since the check: fresh 1-1
linux: now 6.18.2-1 (the check found 6.18.1-1)"
now_plan=$'linux\t6.18.1-1\nzsh\t5.9-1'
check "nothing published since" "$(late_lines)" ""
check "its heading" "$(karchy-i18n update.publishedSince)" "Published since the check, and part of this update too:"

# The lines said as a step runs.
check "warn and note" "$(warn "$(karchy-i18n update.nvidiaStale | sed '2,$s/^/        /')"; note "$(karchy-i18n update.stillNeeded thunar)")" \
"      ! Warning: the NVIDIA driver was updated. Until you restart, apps you open run
        without the graphics card: they draw slowly, and games may not start.
      thunar stays: another installed package still needs it"
check "a failed step" "$(karchy-i18n update.stepFailed "sudo pacman -Syu")" \
  "The update stopped: this step failed: sudo pacman -Syu. Nothing was changed. Fix the cause and run karchy update again."
check "failed migrations" "$(karchy-i18n --count 2 update.installedMigrationsFailed 2)" \
  "Installed, but 2 migrations failed; they run again at the next update."

echo "update-summary: $pass passed, $failures failed"
((failures == 0))
