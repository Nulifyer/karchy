# Back to the distribution's Hyprland (D-227). karchy built its own hyprland
# and hyprpm (0.57.2-101 and later, packaged by karchy-pkgs) so the titlebars
# plugin matched them; now the plugin is compiled on the computer for
# whichever Hyprland is installed, and [karchy] carries no Hyprland. karchy's
# build has a higher pkgrel than Arch's and CachyOS's for the same release,
# so pacman would keep it: this reinstalls hyprland and hyprpm from the first
# repository after [karchy] that has them (CachyOS's tuned build where
# CachyOS is configured, otherwise Arch's), in one transaction with the
# titlebars package, whose hook then builds the plugin for that Hyprland.
# Safe while a session runs: the running Hyprland keeps its own files until
# the next sign-in, as after any Hyprland update. Nothing to do on a machine
# that already has another build. A failed transaction leaves everything as
# it was, and the next update tries again.
(( EUID == 0 )) || { echo "not root: nothing changed"; exit 0; }

# The first repository, other than [karchy], whose database has NAME.
repo_of() {
  local repo
  for repo in $(pacman-conf --repo-list); do
    [[ $repo == karchy ]] && continue
    if pacman -Sl "$repo" 2>/dev/null | awk -v name="$1" '$2 == name { found = 1 } END { exit !found }'; then
      echo "$repo"
      return 0
    fi
  done
  return 1
}

targets=()
for name in hyprland hyprpm; do
  pacman -Qi "$name" 2>/dev/null | grep -q '^Packager *: karchy-pkgs' || continue
  repo=$(repo_of "$name") || { echo "no repository other than [karchy] has $name"; exit 1; }
  targets+=("$repo/$name")
done
if ((${#targets[@]} == 0)); then
  echo "Hyprland is the distribution's build"
  exit 0
fi
# The titlebars from [karchy] go in the same transaction: an older package
# needed karchy's Hyprland exactly.
pacman -Q karchy-hyprland-titlebars >/dev/null 2>&1 && targets+=(karchy-hyprland-titlebars)

echo "Installing the distribution's Hyprland (${targets[*]})" 2>/dev/null >&3 || true
pacman -S --noconfirm -- "${targets[@]}"
pacman -Q hyprland
cat /var/lib/karchy-hyprland-titlebars/status 2>/dev/null || true
