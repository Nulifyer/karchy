# LocalSend shows its own logo, which has no background: Papirus draws it on a
# light tile, in dark themes too. The icon theme karchy writes into the home
# folder (karchy-theme-set-gnome) names the apps shown with their own icon; it
# is written again here, so the logo is there before the next theme change.
# Without a session to change GNOME's settings in, it does nothing, and the
# next theme change writes it.
command -v karchy-theme-set-gnome >/dev/null || exit 0
karchy-theme-set-gnome || true
