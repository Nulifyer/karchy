# Thunar and the Xfce libraries it brought go in the update that retires them
# (D-206). rc.21's updater, which runs the update that installs rc.22, asks
# `karchy-package-retire removable` only once, so it removes
# thunar-archive-plugin and leaves thunar, which only that plugin needed, and
# Thunar's libraries under it, to a later update. This asks again until
# nothing more can go, with the same guards: only retired packages installed
# as dependencies that nothing installed requires, never forced. A Thunar the
# person installed themselves is theirs and stays. Later updaters do this
# themselves (karchy-update's removal rounds).
(( EUID == 0 )) || { echo "not root: nothing removed"; exit 0; }
removed=()
for _round in 1 2 3 4 5 6 7 8; do
  mapfile -t removable < <(karchy-package-retire removable 2>/dev/null || true)
  ((${#removable[@]} > 0)) || break
  pacman -Rn --noconfirm -- "${removable[@]}" >/dev/null || { echo "couldn't remove ${removable[*]}; the next update tries again"; break; }
  removed+=("${removable[@]}")
done
if ((${#removed[@]} > 0)); then echo "removed ${removed[*]}"; else echo "nothing to remove"; fi
