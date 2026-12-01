# [karchy] goes first among pacman's repositories (D-217). karchy now builds
# its own Hyprland with the titlebars plugin, and pacman upgrades a package
# from the first repository that has its name: with [karchy] last, CachyOS's
# or Arch's newer Hyprland would replace karchy's, and the plugin, which
# needs karchy's build exactly, would stop the update. The update that brings
# this already moved the machine to karchy's Hyprland (the plugin's exact
# dependency pulls it from [karchy] whatever the order); from now on pacman
# keeps it there. The [karchy] section moves with its comment; nothing else
# in pacman.conf changes, and a pacman.conf without [karchy] is left alone.
(( EUID == 0 )) || { echo "not root: nothing changed"; exit 0; }
/usr/lib/karchy/pacman-repo-first /etc/pacman.conf
grep -E '^\[[^]]+\]' /etc/pacman.conf | grep -vx '\[options\]' | head -n 1
