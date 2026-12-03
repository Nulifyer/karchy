#!/bin/bash
# The welcome (D-253): a new account's user-setup leaves the mark the shell's
# welcome service takes, karchy-welcome opens the window, and the Welcome app
# and the window rule are where the packages and Hyprland find them.
# Usage: tests/welcome.sh [checkout]
root=${1:-$(cd "$(dirname "$0")/.." && pwd)}
fails=0
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT

ok() { echo "ok   $1"; }
bad() { echo "FAIL $1"; fails=1; }

# Stand-ins for what user-setup and karchy-welcome call.
mkdir -p "$scratch/bin" "$scratch/home"
for cmd in karchy-migrate karchy-agent-skills karchy-theme-set; do
  printf '#!/bin/bash\nexit 0\n' >"$scratch/bin/$cmd"
done
printf '#!/bin/bash\nprintf "%%s\\n" "$*" >>"%s/shell-calls"\n' "$scratch" >"$scratch/bin/karchy-shell"
chmod +x "$scratch/bin/"*

# A new account gets the mark; running it again keeps one.
if HOME=$scratch/home PATH=$scratch/bin:$PATH bash "$root/system/users/user-setup" >/dev/null 2>&1 &&
  [[ -f $scratch/home/.local/state/karchy/welcome ]]; then
  ok "user-setup leaves the welcome mark"
else
  bad "user-setup leaves the welcome mark"
fi

# The service takes the mark from the path user-setup writes.
if grep -q '"/karchy/welcome"' "$root/shell/plugins/welcome/Service.qml" &&
  grep -q '/.local/state/karchy/welcome"' "$root/system/users/user-setup"; then
  ok "the service and user-setup name the same mark"
else
  bad "the service and user-setup name the same mark"
fi

# karchy-welcome asks the shell for the window.
PATH=$scratch/bin:$PATH KARCHY_PATH=$root "$root/bin/karchy-welcome"
if [[ $(cat "$scratch/shell-calls" 2>/dev/null) == "shell summon karchy.welcome {}" ]]; then
  ok "karchy-welcome summons karchy.welcome"
else
  bad "karchy-welcome summons karchy.welcome: $(cat "$scratch/shell-calls" 2>/dev/null)"
fi

# The plugin is a service and a panel, and the window's title is the rule's.
if jq -e '.id == "karchy.welcome" and (.kinds | index("service")) and (.kinds | index("panel"))' \
  "$root/shell/plugins/welcome/manifest.json" >/dev/null &&
  grep -q 'windowTitle: "Welcome"' "$root/shell/plugins/welcome/Window.qml" &&
  grep -q 'title = "^Welcome$" }, { float = true }' "$root/default/hypr/apps/system.lua"; then
  ok "manifest, title and float rule agree"
else
  bad "manifest, title and float rule agree"
fi

# The Welcome app runs the command and is packaged with its icon.
desktop=$root/default/applications/karchy-welcome.desktop
if grep -qx 'Exec=karchy-welcome' "$desktop" && grep -qx 'Icon=karchy-welcome' "$desktop" &&
  [[ -f $root/system/icons/karchy-welcome.svg ]] &&
  grep -q 'default/applications/karchy-welcome.desktop' "$root/packaging/pkgbuilds/karchy/PKGBUILD"; then
  ok "the Welcome app is packaged"
else
  bad "the Welcome app is packaged"
fi
if command -v desktop-file-validate >/dev/null; then
  if desktop-file-validate "$desktop"; then ok "the desktop file validates"; else bad "the desktop file validates"; fi
fi

# Omarchy's first-run strings had no caller.
if grep -q '"firstRun\.' "$root/default/i18n/en/cli.json"; then bad "no firstRun strings"; else ok "no firstRun strings"; fi

exit $fails
