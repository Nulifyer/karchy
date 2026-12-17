-- Refer to https://wiki.hypr.land/Configuring/Basics/Variables/

local active_border_color = { colors = { "rgba(33ccffee)", "rgba(00ff99ee)" }, angle = 45 }
local inactive_border_color = "rgba(595959aa)"

hl.config({
  general = {
    gaps_in = 5,
    gaps_out = 10,
    border_size = 2,

    col = {
      active_border = active_border_color,
      inactive_border = inactive_border_color,
    },

    resize_on_border = true,
    extend_border_grab_area = 8,
    hover_icon_on_border = true,
    allow_tearing = false,
    layout = "dwindle",

    -- A floating window dragged within 10 pixels of a screen edge or of
    -- another window sticks to it, the gap a tile would have left between
    -- them (D-274). Tiles are placed by their layout and don't stick.
    snap = {
      enabled = true,
      window_gap = 10,
      monitor_gap = 10,
      respect_gaps = true,
    },
  },

  decoration = {
    rounding = 0,

    shadow = {
      enabled = false,
    },

    blur = {
      enabled = false,
    },
  },

  group = {
    col = {
      border_active = active_border_color,
      border_inactive = inactive_border_color,
    },

    groupbar = {
      font_size = 12,
      font_family = "sans-serif", -- window titles are text for reading (D-149)
      font_weight_active = "ultraheavy",
      font_weight_inactive = "normal",
      indicator_height = 1,
      indicator_gap = 5,
      height = 22,
      gaps_in = 5,
      gaps_out = 0,
      text_color = "rgb(ffffff)",
      text_color_inactive = "rgba(ffffff90)",
      col = {
        active = "rgba(00000040)",
        inactive = "rgba(00000020)",
      },
      gradients = true,
      gradient_rounding = 0,
      gradient_round_only_edges = false,
    },
  },

  animations = {
    enabled = true,
  },
})

-- Default animations, see https://wiki.hypr.land/Configuring/Advanced-and-Cool/Animations/
hl.curve("easeOutQuint", { type = "bezier", points = { { 0.23, 1 }, { 0.32, 1 } } })
hl.curve("easeInOutCubic", { type = "bezier", points = { { 0.65, 0.05 }, { 0.36, 1 } } })
hl.curve("linear", { type = "bezier", points = { { 0, 0 }, { 1, 1 } } })
hl.curve("almostLinear", { type = "bezier", points = { { 0.5, 0.5 }, { 0.75, 1.0 } } })
hl.curve("quick", { type = "bezier", points = { { 0.15, 0 }, { 0.1, 1 } } })

-- Speed is in tenths of a second: a window moves in 303 ms and opens in
-- 328 ms, a layer comes in 320 ms, a fade takes 242 ms.
hl.animation({ leaf = "global", enabled = true, speed = 8, bezier = "default" })
hl.animation({ leaf = "border", enabled = true, speed = 4.31, bezier = "easeOutQuint" })
hl.animation({ leaf = "windows", enabled = true, speed = 3.03, bezier = "easeOutQuint" })
hl.animation({ leaf = "windowsIn", enabled = true, speed = 3.28, bezier = "easeOutQuint", style = "popin 87%" })
hl.animation({ leaf = "windowsOut", enabled = true, speed = 1.19, bezier = "linear", style = "popin 87%" })
hl.animation({ leaf = "fadeIn", enabled = true, speed = 1.38, bezier = "almostLinear" })
hl.animation({ leaf = "fadeOut", enabled = true, speed = 1.17, bezier = "almostLinear" })
hl.animation({ leaf = "fade", enabled = true, speed = 2.42, bezier = "quick" })
hl.animation({ leaf = "fadeSwitch", enabled = false })
hl.animation({ leaf = "layers", enabled = true, speed = 3.05, bezier = "easeOutQuint" })
hl.animation({ leaf = "layersIn", enabled = true, speed = 3.2, bezier = "easeOutQuint", style = "fade" })
hl.animation({ leaf = "layersOut", enabled = true, speed = 1.2, bezier = "linear", style = "fade" })
hl.animation({ leaf = "fadeLayersIn", enabled = true, speed = 1.43, bezier = "almostLinear" })
hl.animation({ leaf = "fadeLayersOut", enabled = true, speed = 1.11, bezier = "almostLinear" })
hl.animation({ leaf = "workspaces", enabled = false })

hl.config({
  dwindle = {
    preserve_split = true,
    -- A new window opens to the right of (or below) the one it shares with.
    force_split = 2,
    -- A tile dragged onto another lands on the side of it the pointer is
    -- on: left, right, above or below, as on COSMIC. Hyprland reads this only
    -- for a drop, so where new windows open stays force_split's.
    precise_mouse_move = true,
  },

  scrolling = {
    column_width = 0.49,
  },

  master = {
    new_status = "master",
  },

  misc = {
    disable_hyprland_logo = true,
    disable_splash_rendering = true,
    background_color = "rgb(000000)",
    disable_scale_notification = true,
    focus_on_activate = true,
    anr_missed_pings = 3,
    on_focus_under_fullscreen = 1,
    initial_workspace_tracking = 0,
    -- Variable refresh is off until a display is given it in Settings ›
    -- Displays, whose line for that display (its monitor rule's vrr) wins
    -- over this. In fullscreen apps only, it blanks some Intel and AMD
    -- displays at every change to and from fullscreen and can throw
    -- fullscreen video back out. For the same reason no fullscreen window is
    -- handed to the screen directly (render.direct_scanout stays off): each
    -- hand-over is a mode change, a black flash.
    vrr = 0,
    -- Let a fresh shell re-acquire the session lock after the lock client
    -- died, so karchy-restart-shell can recover the LOCK failsafe.
    allow_session_lock_restore = true,
    -- Don't chime on every terminal BEL (tab-completion misses, TUI alerts):
    -- Hyprland 0.57 plays a sound for each xdg-system-bell ring, and foot
    -- forwards each BEL there. A compositor older than 0.57 lacks the option.
    bell_sound = hl.get_config("misc.bell_sound") ~= nil and "none" or nil,
  },

  cursor = {
    hide_on_key_press = true,
    warp_on_change_workspace = 1,
  },

  render = {
    -- An HDR monitor switches to HDR while a fullscreen app shows HDR
    -- content, and back after (user 2026-11-16; Hyprland's default). Omarchy
    -- turned this off for SDR looking washed out on a Pro Display XDR.
    cm_auto_hdr = 1,
  },

  binds = {
    hide_special_on_workspace_change = true,
  },
})
