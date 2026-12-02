# karchy theme colors for Hyprland's own dialogs (hyprland-dialog: "… is not
# responding", and its other questions), generated from the current theme's
# colors.toml and read through ~/.config/hypr/hyprtoolkit.conf. They match the
# shell's cards: the theme's background, outlined buttons, the accent, the
# shell's monospace font and Hyprland's corner rounding.
background = rgb({{ background_strip }})
base = rgb({{ mix_strip background foreground 0.04 }})
alternate_base = rgb({{ mix_strip background foreground 0.12 }})
text = rgb({{ foreground_strip }})
bright_text = rgb({{ bright_foreground_strip }})
accent = rgb({{ accent_strip }})
accent_secondary = rgb({{ mix_strip accent background 0.35 }})
font_family = monospace
font_family_monospace = monospace
rounding_large = {{ rounding }}
rounding_small = {{ rounding_control }}
