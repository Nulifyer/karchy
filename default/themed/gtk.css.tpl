/* karchy theme colors for GTK 3, generated from the current theme's
   colors.toml. karchy-theme-set-gnome layers them on adw-gtk3 in a generated
   theme (~/.local/share/themes/karchy-*), whose name change makes open GTK 3
   apps reload them. */

@define-color accent_color {{ accent }};
@define-color accent_bg_color {{ accent }};
@define-color accent_fg_color {{ background }};

@define-color window_bg_color {{ background }};
@define-color window_fg_color {{ foreground }};
@define-color view_bg_color {{ background }};
@define-color view_fg_color {{ foreground }};

@define-color headerbar_bg_color {{ dark_background }};
@define-color headerbar_fg_color {{ foreground }};
@define-color headerbar_backdrop_color {{ dark_background }};
@define-color sidebar_bg_color {{ dark_background }};
@define-color sidebar_fg_color {{ foreground }};
@define-color secondary_sidebar_bg_color {{ dark_background }};

@define-color card_bg_color {{ lighter_background }};
@define-color card_fg_color {{ foreground }};
@define-color popover_bg_color {{ lighter_background }};
@define-color popover_fg_color {{ foreground }};
@define-color dialog_bg_color {{ lighter_background }};
@define-color dialog_fg_color {{ foreground }};

@define-color destructive_color {{ red }};
@define-color destructive_bg_color {{ red }};
@define-color destructive_fg_color {{ background }};
@define-color error_color {{ red }};
@define-color warning_color {{ yellow }};
@define-color success_color {{ green }};

/* Message dialogs ("Save changes?") as the shell's own card: the theme's
   background, a border in the window border's colour, Hyprland's corner
   rounding, and the shell's buttons: an outline each, the default one
   filled with the accent, a destructive one in the error colour (D-244).
   Most GTK 3 apps' message dialogs are drawn by the shell itself
   (karchy-message-dialog, D-245); these rules are for the rest, and for
   GTK's dialog when the shell isn't running. */
messagedialog.csd decoration {
  border-radius: {{ rounding }}px;
  box-shadow: 0 0 0 2px {{ gradient_start hyprland_active_border accent }}, 0 6px 24px alpha(black, 0.4);
}
messagedialog.csd > .titlebar,
messagedialog.csd > .titlebar:backdrop,
messagedialog.csd > headerbar.titlebar:first-child,
messagedialog.csd > headerbar.titlebar:first-child:backdrop {
  background-color: {{ background }};
  border-radius: {{ rounding }}px {{ rounding }}px 0 0;
}
messagedialog.csd.background {
  background-color: {{ background }};
  color: {{ foreground }};
  border-radius: 0 0 {{ rounding }}px {{ rounding }}px;
}
messagedialog.csd .dialog-action-area {
  padding: 16px 24px 24px 24px;
}
messagedialog.csd .dialog-action-area button,
messagedialog.csd .dialog-action-area button:backdrop {
  margin: 0 4px;
  padding: 6px 16px;
  border-radius: {{ rounding_control }}px;
  -gtk-outline-radius: {{ rounding_control }}px;
  font-weight: normal;
  color: {{ foreground }};
  background-color: alpha({{ foreground }}, 0.04);
  box-shadow: inset 0 0 0 1px alpha({{ foreground }}, 0.4);
}
messagedialog.csd .dialog-action-area button:hover {
  background-color: alpha({{ foreground }}, 0.12);
}
messagedialog.csd .dialog-action-area button:active {
  background-color: alpha({{ foreground }}, 0.22);
}
messagedialog.csd .dialog-action-area button:focus {
  box-shadow: inset 0 0 0 2px {{ accent }};
}
messagedialog.csd .dialog-action-area button.default,
messagedialog.csd .dialog-action-area button.suggested-action {
  font-weight: bold;
  color: {{ background }};
  background-color: {{ accent }};
  box-shadow: inset 0 0 0 1px {{ accent }};
}
messagedialog.csd .dialog-action-area button.default:hover,
messagedialog.csd .dialog-action-area button.suggested-action:hover {
  background-color: mix({{ accent }}, {{ foreground }}, 0.15);
}
messagedialog.csd .dialog-action-area button.default:focus,
messagedialog.csd .dialog-action-area button.suggested-action:focus {
  box-shadow: inset 0 0 0 1px {{ accent }}, inset 0 0 0 3px {{ background }};
}
messagedialog.csd .dialog-action-area button.destructive-action {
  color: {{ red }};
  background-color: transparent;
  box-shadow: inset 0 0 0 1px {{ red }};
}
messagedialog.csd .dialog-action-area button.destructive-action:hover {
  background-color: alpha({{ red }}, 0.12);
}
