/* karchy theme colors for GTK 4 (libadwaita) apps, imported by
   ~/.config/gtk-4.0/gtk.css: the same named colors as GTK 3
   (gtk.css.tpl), so Mission Center, GNOME Disks and other GTK 4 apps
   match the shell. Open apps follow a theme switch live: the GTK theme's
   name changes with every switch (karchy-theme-set-gnome), which makes
   them reload this file. */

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

/* Alert dialogs ("Save Changes?") as the shell's own card: the theme's
   background, a border in the window border's colour, Hyprland's corner
   rounding, and the shell's buttons: an outline each, the suggested one
   filled with the accent, a destructive one in the error colour. The same
   rules as GTK 3's message dialog (gtk.css.tpl). */
dialog-host > dialog.alert sheet,
window.messagedialog,
window.dialog-window.alert,
window.dialog.message {
  background-color: {{ background }};
  color: {{ foreground }};
}
dialog-host > dialog.alert sheet,
window.messagedialog.csd:not(.solid-csd),
window.dialog-window.alert.csd:not(.solid-csd),
window.dialog.message.csd:not(.solid-csd) {
  border-radius: {{ rounding }}px;
  box-shadow: 0 0 0 2px {{ gradient_start hyprland_active_border accent }}, 0 6px 24px alpha(black, 0.4);
}
dialog-host > dialog.alert sheet .body-scrolled-window > viewport,
window.dialog-window.alert .body-scrolled-window > viewport {
  border-top-left-radius: {{ rounding }}px;
  border-top-right-radius: {{ rounding }}px;
}
window.messagedialog .response-area > button,
dialog.alert .response-area > button,
window.dialog.message .dialog-action-area > button {
  padding: 6px 16px;
  border-radius: {{ rounding_control }}px;
  font-weight: normal;
  color: {{ foreground }};
  background-color: alpha({{ foreground }}, 0.04);
  box-shadow: inset 0 0 0 1px alpha({{ foreground }}, 0.4);
}
window.messagedialog .response-area > button:hover,
dialog.alert .response-area > button:hover,
window.dialog.message .dialog-action-area > button:hover {
  background-color: alpha({{ foreground }}, 0.12);
}
window.messagedialog .response-area > button:active,
dialog.alert .response-area > button:active,
window.dialog.message .dialog-action-area > button:active {
  background-color: alpha({{ foreground }}, 0.22);
}
window.messagedialog .response-area > button:focus-visible,
dialog.alert .response-area > button:focus-visible,
window.dialog.message .dialog-action-area > button:focus-visible {
  outline: 2px solid {{ accent }};
  outline-offset: -2px;
}
window.messagedialog .response-area > button.suggested-action,
dialog.alert .response-area > button.suggested-action,
window.dialog.message .dialog-action-area > button.suggested-action,
window.dialog.message .dialog-action-area > button.default {
  font-weight: bold;
  color: {{ background }};
  background-color: {{ accent }};
  box-shadow: inset 0 0 0 1px {{ accent }};
}
window.messagedialog .response-area > button.suggested-action:hover,
dialog.alert .response-area > button.suggested-action:hover,
window.dialog.message .dialog-action-area > button.suggested-action:hover,
window.dialog.message .dialog-action-area > button.default:hover {
  background-color: mix({{ accent }}, {{ foreground }}, 0.15);
}
window.messagedialog .response-area > button.suggested-action:focus-visible,
dialog.alert .response-area > button.suggested-action:focus-visible,
window.dialog.message .dialog-action-area > button.suggested-action:focus-visible,
window.dialog.message .dialog-action-area > button.default:focus-visible {
  outline-color: {{ background }};
  outline-offset: -4px;
}
window.messagedialog .response-area > button.destructive-action,
dialog.alert .response-area > button.destructive-action,
window.dialog.message .dialog-action-area > button.destructive-action {
  color: {{ red }};
  background-color: transparent;
  box-shadow: inset 0 0 0 1px {{ red }};
}
window.messagedialog .response-area > button.destructive-action:hover,
dialog.alert .response-area > button.destructive-action:hover,
window.dialog.message .dialog-action-area > button.destructive-action:hover {
  background-color: alpha({{ red }}, 0.12);
}
