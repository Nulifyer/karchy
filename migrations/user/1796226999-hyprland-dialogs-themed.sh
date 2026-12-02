# Hyprland's own dialogs ("… is not responding") follow the theme, and GTK's
# message and alert dialogs look like the shell's cards. hyprtoolkit reads
# only ~/.config/hypr/hyprtoolkit.conf, so a person without one gets karchy's,
# which sources the theme's; one of their own is left alone. The current theme
# is applied again so its new templates (hyprtoolkit.conf, GTK's dialog rules)
# are rendered.
#
# stdin is not the terminal, so the browser's part of a theme change can't
# stop to ask for a password while this output goes to a log.
config=${XDG_CONFIG_HOME:-$HOME/.config}/hypr/hyprtoolkit.conf
if [[ ! -e $config && -f /etc/skel/.config/hypr/hyprtoolkit.conf ]]; then
  mkdir -p "${config%/*}"
  cp /etc/skel/.config/hypr/hyprtoolkit.conf "$config"
fi
karchy-theme-refresh </dev/null
