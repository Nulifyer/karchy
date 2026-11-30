# The VPN is part of karchy (D-156): karchy-settings installs it at the paths
# the karchy-vpn add-on used, so a VPN set up with the add-on carries on
# with its configuration, mode and units. The add-on became an empty
# transitional package; marked as a dependency, the next `karchy update`
# removes it (default/karchy/retired-packages). The add-on's place in each
# person's bar goes with user/1795539895-vpn-in-core.sh.
if [[ -n $(pacman -Qqe karchy-vpn 2>/dev/null) ]]; then
  pacman -D --asdeps karchy-vpn >/dev/null
fi
