-- https://wiki.hypr.land/Configuring/Basics/Variables/#input

local keyboard = require("default.hypr.keyboard")

-- Caps Lock is Caps Lock, and Shift + Caps Lock is the compose key (see
-- keyboard.xkb). Settings › Input can choose another compose key.
local xkb = keyboard.xkb("karchy:shift_caps_compose")

hl.config({
  input = {
    kb_layout = xkb.layout,
    kb_variant = xkb.variant,
    kb_model = "",
    kb_options = xkb.options,
    kb_rules = "",
    follow_mouse = 1,
    -- Focus follows the pointer when it crosses into another window, not
    -- whenever it moves. With Hyprland's default (true) a window opened by a
    -- click -- a terminal from a Settings button -- got the keyboard and lost
    -- it at once to the window under the pointer, so typing and Alt+F4 went
    -- to Settings instead (D-196).
    mouse_refocus = false,
    sensitivity = 0,

    repeat_rate = 40,
    repeat_delay = 250,
    numlock_by_default = true,

    touchpad = {
      natural_scroll = true,
      clickfinger_behavior = true,
    },
  },

  misc = {
    key_press_enables_dpms = true,
    mouse_move_enables_dpms = true,
  },
})

-- Scroll nicely in the terminal. TUIs launched under their own app-id
-- (org.karchy.agent in the console, org.karchy.btop, TUI.float, ...) no longer
-- carry the terminal's class, but their initial title is still the terminal's
-- name, so they are matched by that to scroll at the same rate.
local function terminal_scroll(class, title, factor)
  o.window(class, { scroll_touchpad = factor })
  o.window({ class = "(org\\.karchy\\..*|TUI\\..*)", initial_title = title }, { scroll_touchpad = factor })
end

-- karchy's touchpad scrolling speed, and each terminal's beside it.
local TOUCHPAD_SCROLL = 0.4
local TERMINAL_SCROLL = {
  { "(Alacritty|kitty)", "(Alacritty|kitty)", 1.5 },
  -- foot only applies its scrollback multiplier to wheel clicks, not precise touchpad scrolling.
  { "foot", "foot", 2.0 },
  { "com.mitchellh.ghostty", "Ghostty", 0.2 },
}

-- The touchpad's scrolling speed everywhere (Settings › Input's slider; D-216).
-- A window's scroll_touchpad replaces input.touchpad.scroll_factor instead of
-- multiplying it, so the terminals' rules are written again at the same
-- ratio to it: a later rule wins over an earlier one. In ~/.config/hypr/input.lua,
-- o.touchpad_scroll(0.6) sets both, where scroll_factor alone leaves the
-- terminals as they were.
function o.touchpad_scroll(factor)
  hl.config({ input = { touchpad = { scroll_factor = factor } } })
  for _, terminal in ipairs(TERMINAL_SCROLL) do
    terminal_scroll(terminal[1], terminal[2], terminal[3] * factor / TOUCHPAD_SCROLL)
  end
end

o.touchpad_scroll(TOUCHPAD_SCROLL)
