#!/bin/bash
# What karchy update prints before it asks (its summary in the Updates
# window's groups, the same whether a person or the window's Install started
# it, and what changed since the Updates window checked), from the script's own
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
fns=$(awk '/^(say|step|note|good|warn|fail|name_apps|restart_rank|friendly|is_karchy|classify_changes|update_total|show_summary|show_totals|plan_lines|plan_difference|late_lines)\(\) \{/,/^}/' "$root/bin/karchy-update")
eval "$fns"
bold="" dim="" reset="" blue="" yellow="" green="" red=""
export COLUMNS=100
is_karchy() { [[ $1 == karchy || $1 == karchy-* || $1 == guget ]]; }
karchy_count=0 app_count=0 system_count=0 needs_restart=false classified="" collapsed="" system_rows=0
hides=$root/default/karchy/launcher.hides
catalog=$root/default/karchy/quick-install.json

# A made-up computer: launcher entries as files, named by karchy-update's
# own name_apps with karchy's hide list and Quick Install's catalog.
# entry <package> <id> <Name> [hidden]
mkdir -p "$tmp/applications"
entry() {
  printf '[Desktop Entry]\nName=%s\n' "$3" >"$tmp/applications/$2.desktop"
  [[ -z ${4:-} ]] || echo "NoDisplay=true" >>"$tmp/applications/$2.desktop"
  echo "$tmp/applications/$2.desktop is owned by $1 1-1" >>"$tmp/owners"
}
entry firefox firefox "Firefox"
entry steam steam "Steam (Runtime)"
entry thunar thunar-bulk-rename "Bulk Rename"
entry thunar thunar "Thunar File Manager"
entry loupe org.gnome.Loupe "Image Viewer"
entry qt6-tools assistant "Qt Assistant"
entry qt6-tools designer "Qt Widgets Designer"
entry btop btop "btop++"
entry cmake cmake-gui "CMake" hidden
entry code-bin code-url-handler "Code - URL Handler" hidden
entry code-bin code "Code"
entry nvidia-settings nvidia-settings "NVIDIA Settings"
entry karchy-settings karchy-settings "Settings"
entry lutris net.lutris.Lutris "Lutris"
declare -A app_name=() catalog_app=() aur_names=() explicit=()
for p in firefox steam claude-code lutris wine-staging guget linux-cachyos-headers linux-cachyos sudo; do explicit[$p]=1; done
name_apps < <(sort "$tmp/owners")
named() { for p in "$@"; do printf '%s=%s ' "$p" "${app_name[$p]:--}"; done; }
# The catalog's name for what you installed, every package of its entry;
# the entry named as the package is; else the first you'd see. Not a hidden
# entry (btop is on karchy's list), not a dependency the catalog also offers.
check "an app's name" "$(named firefox steam claude-code lutris wine-staging thunar loupe qt6-tools code-bin)" \
  "firefox=Firefox steam=Steam claude-code=Claude Code lutris=Lutris wine-staging=wine-staging thunar=Thunar File Manager loupe=Image Viewer qt6-tools=Qt Assistant code-bin=Code "
check "not apps" "$(named btop cmake lazygit sudo)" "btop=- cmake=- lazygit=- sudo=- "

# One grouping, as the Updates window has it (D-81): every package in one of
# karchy, Apps and System. An app [karchy] carries is an app; what needs a
# restart is System, the kernel first and the firmware's packages last, so
# the rows that show are the ones that matter; an AUR package is an app or
# a system package like any other, and its row says so.
before=0.1.4 latest=0.1.5 size="512.0 MiB" held_line=""
row() { printf '%s\t%s\t%s\n' "$1" "$3" "$2"; }
changes=$(
  row zsh 5.9-1 5.9-2; row karchy-shell 0.1.4-1 0.1.5-1; row karchy 0.1.4-1 0.1.5-1; row guget 0.9.1-1 0.9.2-1
  row karchy-settings 0.1.4-1 0.1.5-1; row firefox 140.0-1 141.0-1; row claude-code 2.1.352-1 2.1.353-1
  row wine-staging 11.1-1 11.2-1; row t3code-bin 0.1.16-1 0.1.17-1; row nvidia-settings 590.48-1 600.12-1
  row btop 1.4.5-1 1.4.6-1; row cmake 4.5.1-1 4.5.2-1; row newlib "" 1.0-1; row paru-bin 2.1.0-1 2.1.1-1
  row linux-firmware 20261110-1 20261210-1
  for part in amd amdgpu atheros broadcom cirrus intel mediatek nvidia other radeon realtek ti whence marvell; do
    row "linux-firmware-$part" 20261110-1 20261210-1
  done
  row linux-cachyos 7.3.9-1 7.3.10-1; row linux-cachyos-headers 7.3.9-1 7.3.10-1; row linux-api-headers 6.17-1 6.18-1
  row linux-cachyos-nvidia-open 7.3.9-1 7.3.10-1; row nvidia-utils 590.48-1 600.12-1; row nvidia-container-toolkit 1.18.0-1 1.18.1-1
  row glibc 2.43+r5+g856c426a7534-1 2.43+r12+g0a1b2c3d4e5f-1; row mesa 1:26.2.3-1 1:26.2.4-1
)
entry t3code-bin t3code "T3 Code"
aur_names=([t3code-bin]=1 [paru-bin]=1)
name_apps < <(sort "$tmp/owners")
retire_remove=(thunar) retire_keep=(mousepad)
classify_changes
check "counts" "$karchy_count $app_count $system_count $(update_total) $needs_restart" "3 6 28 38 true"
check "summary" "$(show_summary)" "
      karchy (3)
        karchy                  0.1.4 → 0.1.5
        karchy-settings         0.1.4 → 0.1.5
        karchy-shell            0.1.4 → 0.1.5

      Apps (6)
        Claude Code             2.1.352-1 → 2.1.353-1  claude-code
        Firefox                   140.0-1 → 141.0-1
        Guget                     0.9.1-1 → 0.9.2-1
        NVIDIA Settings          590.48-1 → 600.12-1   nvidia-settings
        T3 Code                  0.1.16-1 → 0.1.17-1   t3code-bin  AUR
        wine-staging               11.1-1 → 11.2-1

      System (28)
        Linux kernel               7.3.9-1 → 7.3.10-1    ↻  linux-cachyos
        NVIDIA driver              7.3.9-1 → 7.3.10-1    ↻  linux-cachyos-nvidia-open
        NVIDIA driver             590.48-1 → 600.12-1    ↻  nvidia-utils
        Graphics drivers (Mesa) 1:26.2.3-1 → 1:26.2.4-1  ↻  mesa
        C library (glibc)       2.43+r5+g856c426a7534-1 → 2.43+r12+g0a1b2c3d4e5f-1  ↻  glibc
        Device firmware         20261110-1 → 20261210-1  ↻  15 packages

      No longer part of karchy (1)
        thunar                  Removed
        mousepad                Kept, you installed it

      38 updates · 512.0 MiB to download
      ↻ A restart finishes this update."
# After the restart rows, by name: the headers, the NVIDIA tools and a
# hidden launcher's package are plain system packages that need no restart.
check "the rest of System" "$(show_summary all | sed -n '/linux-firmware-whence/,/zsh/p' | sed 's/  */ /g')" " Device firmware 20261110-1 → 20261210-1 ↻ linux-firmware-whence
 btop 1.4.5-1 → 1.4.6-1
 cmake 4.5.1-1 → 4.5.2-1
 Linux kernel headers 7.3.9-1 → 7.3.10-1 linux-cachyos-headers
 linux-api-headers 6.17-1 → 6.18-1
 newlib new → 1.0-1
 nvidia-container-toolkit 1.18.0-1 → 1.18.1-1
 paru-bin 2.1.0-1 → 2.1.1-1 AUR
 zsh 5.9-1 → 5.9-2"
# A row stays inside the terminal: the package's name is what goes.
check "inside 100 columns" "$(show_summary all | awk '{ n = length($0); if (n > m) m = n } END { print (m <= 100) ? "yes" : m }')" "yes"
check "inside 80 columns" "$(COLUMNS=80 show_summary | grep -E 'C library|Linux kernel ')" \
"        Linux kernel            7.3.10-1    ↻  linux-cachyos
        C library (glibc)       2.43+r12+g0a1b2c3d4e5f-1  ↻  glibc"
# With no terminal and no COLUMNS (karchy update started by the Updates
# window, or in CI's VM), under karchy-update's own set -e: the same summary at
# 100 columns, and the script goes on.
check "no terminal" "$(setsid -w env -u COLUMNS bash -c 'set -euo pipefail; eval "$1"; show_summary; echo finished' _ \
  "$(declare -f; declare -p classified collapsed karchy_count app_count system_count system_rows needs_restart retire_remove retire_keep size latest held_line before bold dim reset blue yellow green red 2>/dev/null)" 2>&1 </dev/null)" \
  "$(show_summary; echo finished)"
check "what needs a restart" "$(for p in linux linux-lts linux-cachyos linux-cachyos-lts-nvidia-open nvidia-utils lib32-nvidia-utils nvidia-open-dkms nvidia-580xx-utils mesa glibc systemd amd-ucode hyprland linux-firmware linux-firmware-nvidia; do restart_rank "$p"; done | paste -sd' ' -)" \
  "1 1 1 2 2 2 2 2 3 4 5 6 7 8 8"
check "what needs none" "$(for p in linux-headers linux-cachyos-headers linux-api-headers nvidia-settings nvidia-container-toolkit libva-nvidia-driver zsh; do restart_rank "$p"; done | paste -sd' ' -)" \
  "0 0 0 0 0 0 0"
# The plan the window reads has the same rows in the same order.
check "the plan's rows" "$(jq -Rrn '[inputs | select(length > 0) | split("\u001f") | .[0] + ":" + .[2]] | .[0:12] | join(" ")' <<<"$classified")" \
  "karchy:karchy karchy:karchy-settings karchy:karchy-shell app:claude-code app:firefox app:guget app:nvidia-settings app:t3code-bin app:wine-staging system:linux-cachyos system:linux-cachyos-nvidia-open system:nvidia-utils"
# The short System list: what needs a restart, the packages of one name at
# one new version as one row. Two kernels at two versions stay two rows.
check "the short list" "$(cut -d $'\x1f' -f2,3,5,8 <<<"$collapsed" | tr '\037' '|')" "Linux kernel|linux-cachyos|7.3.10-1|1
NVIDIA driver|linux-cachyos-nvidia-open|7.3.10-1|1
NVIDIA driver|nvidia-utils|600.12-1|1
Graphics drivers (Mesa)|mesa|1:26.2.4-1|1
C library (glibc)|glibc|2.43+r12+g0a1b2c3d4e5f-1|1
Device firmware||20261210-1|15"
check "more hidden than shown" "$system_count $system_rows" "28 6"
keep=$changes
changes=$(row linux-cachyos 7.3.9-1 7.3.10-1; row linux-cachyos-lts 6.18.67-1 6.18.68-1; row nvidia-utils 590.48-1 600.12-1
  row lib32-nvidia-utils 590.48-1 600.12-1; row zsh 5.9-1 5.9-2)
retire_remove=() retire_keep=()
classify_changes
check "kernels apart, the driver as one" "$(show_summary | sed -n '/System/,/^$/p')" "      System (5)
        Linux kernel    7.3.9-1 → 7.3.10-1   ↻  linux-cachyos
        Linux kernel  6.18.67-1 → 6.18.68-1  ↻  linux-cachyos-lts
        NVIDIA driver  590.48-1 → 600.12-1   ↻  2 packages"
check "every package" "$(show_summary all | grep -c 'NVIDIA driver\|zsh')" "3"
changes=$keep

# Nothing in System needs a restart: its heading and count, and the question
# offers the list. A nightly version and a dated one stand in one column.
changes=$(for i in 01 02 03; do printf 'lib%s\t2-1\t1-1\n' "$i"; done
  row karchy 0.2.0.r283.gb681abde-1 0.3.0.r3.gc2ab4027-1; row karchy-files 20261203.223152-1 20261217.022212-1)
aur_names=() retire_remove=() retire_keep=(mousepad) size="" latest=""
classify_changes
check "no restart" "$(show_summary)" "
      karchy (2)
        karchy       0.2.0.r283.gb681abde → 0.3.0.r3.gc2ab4027
        karchy-files      20261203.223152 → 20261217.022212

      System (3)

      No longer part of karchy
        mousepad     Kept, you installed it

      5 updates"
check "all of them" "$(show_summary all | grep -c 'lib')" "3"
check "its choice" "$system_rows $(karchy-i18n update.showAll "$system_count")" "0 Show all 3 System updates"
changes=$'systemd\t262.2-1\t262.1-1'
retire_keep=()
classify_changes
check "one, nothing hidden" "$system_count $system_rows $(show_summary | grep -c systemd)" "1 1 1"

check "friendly names" "$(for p in linux-firmware linux-firmware-amd linux linux-cachyos-headers linux-api-headers linux-cachyos-nvidia-open nvidia-open nvidia-settings mesa intel-ucode systemd glibc hyprland zsh; do friendly "$p"; done | paste -sd'|' -)" \
  "Device firmware|Device firmware|Linux kernel|Linux kernel headers|linux-api-headers|NVIDIA driver|NVIDIA driver|nvidia-settings|Graphics drivers (Mesa)|CPU microcode|systemd|C library (glibc)|Hyprland|zsh"

saved_plan=$tmp/plan.json confirmed=2026-12-04T10:00:00Z
echo '{"checked":"2026-12-04T10:00:00Z","changes":[{"name":"linux","new":"6.18.1-1"},{"name":"old","new":"2-1"},{"name":"zsh","new":"5.9-1"}],"retired":{"remove":[]}}' >"$saved_plan"
changes=$'linux\t6.18.2-1\t6.18.0-1\nzsh\t5.9-1\t5.8-1\nfresh\t1-1\t'
retire_remove=(gone)
check "what changed since the check" "$(plan_difference)" "New since the check: fresh 1-1
New since the check: gone (removed)
linux: now 6.18.2-1 (the check found 6.18.1-1)
No longer part of the update: old"
confirmed=2026-12-04T11:00:00Z
check "a list that is gone" "$(plan_difference)" "The list from the earlier check is gone. Here is the list as it is now."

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
