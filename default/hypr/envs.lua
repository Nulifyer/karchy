local paths = require("default.hypr.paths")
local require_optional = require("default.hypr.require_optional")

-- GUM environment variables for styling purposes.
require_optional.module("karchy.current.theme.gum_env")

-- Cursor size.
hl.env("XCURSOR_SIZE", "24")
hl.env("HYPRCURSOR_SIZE", "24")

-- Force all apps to use Wayland.
hl.env("GDK_BACKEND", "wayland,x11,*")
hl.env("QT_QPA_PLATFORM", "wayland;xcb")
hl.env("QT_QPA_PLATFORMTHEME", "gtk3")
-- Open and Save dialogs through the desktop portal, whose file chooser is
-- Files (D-207): GTK 3 apps that use its native file chooser, Firefox (its
-- "automatic" setting follows this), and Chromium and Electron apps ask the
-- portal with this set. GTK 4 apps do so by themselves.
hl.env("GTK_USE_PORTAL", "1")
-- GTK 3 apps that build GTK's file chooser dialog themselves (Mousepad, GIMP,
-- Geany) show Files too, through karchy-file-chooser, a GTK 3 module in the
-- karchy-files package (D-209). GTK3_MODULES, not GTK_MODULES: GTK 2 apps
-- would look for a GTK 2 module of that name. Without Files' shell running,
-- GTK's own dialog shows; KARCHY_FILE_CHOOSER=gtk turns the module off.
-- karchy-message-dialog, beside it, hands GTK 3 apps' message dialogs (VS
-- Code's "Save changes?", Mousepad's) to the shell's card (D-245); without
-- the shell, or with KARCHY_MESSAGE_DIALOG=gtk, GTK's own shows.
hl.env("GTK3_MODULES", "karchy-file-chooser:karchy-message-dialog")
hl.env("MOZ_ENABLE_WAYLAND", "1")
hl.env("OZONE_PLATFORM", "wayland")
hl.env("XDG_SESSION_TYPE", "wayland")

-- GTK 4 apps draw with OpenGL (D-170). GTK 4.16 and newer pick the Vulkan
-- renderer by itself, which on NVIDIA leaves windows blank or crashing, and on
-- AMD made scrolling a long list stutter (Mission Center's Apps and Services
-- pages on a Framework 13 AMD, smooth with this set). To choose another
-- renderer, set GSK_RENDERER with hl.env in your Hyprland config, which loads
-- after this.
hl.env("GSK_RENDERER", "gl")

-- Allow better support for screen sharing (Google Meet, Discord, etc).
hl.env("XDG_CURRENT_DESKTOP", "Hyprland")
hl.env("XDG_SESSION_DESKTOP", "Hyprland")

-- Use XCompose file.
hl.env("XCOMPOSEFILE", paths.home .. "/.XCompose")

-- hyprctl setenv doesn't reach keybind dispatcher env; use hl.env.
hl.env("KARCHY_PATH", paths.karchy_path)

local bin_dir = paths.karchy_path .. "/bin"
local kept = {}
for entry in (os.getenv("PATH") or "/usr/local/bin:/usr/bin"):gmatch("[^:]+") do
  if entry ~= bin_dir then table.insert(kept, entry) end
end
table.insert(kept, 1, bin_dir)
hl.env("PATH", table.concat(kept, ":"))

-- Hardware-specific environment.
require("default.hypr.nvidia")

require("default.hypr.xwayland-scale")

-- X11 apps draw at the monitor's real pixels (sharp, not stretched) and are
-- told the scale through Xft.dpi: default/hypr/xwayland-scale.lua.
hl.config({
  xwayland = {
    force_zero_scaling = true,
  },

  ecosystem = {
    no_update_news = true,
    no_donation_nag = true,
  },
})
