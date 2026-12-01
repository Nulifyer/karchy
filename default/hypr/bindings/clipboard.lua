-- Send with explicit mods to the focused surface by omitting the window target,
-- so universal clipboard shortcuts reach both normal windows and focused
-- layer-shell surfaces such as Karchy panels. A virtual keyboard (wtype) won't
-- do: the physically held SUPER merges into the injected chord at the seat.
-- The down/up split works around Hyprland send_shortcut sometimes leaving
-- synthetic key state stuck/repeating.
-- https://github.com/hyprwm/Hyprland/discussions/14099
local function send_shortcut_once(mods, key)
  return function()
    hl.dispatch(hl.dsp.send_key_state({ mods = mods, key = key, state = "down" }))

    hl.timer(function()
      hl.dispatch(hl.dsp.send_key_state({ mods = mods, key = key, state = "up" }))
    end, { timeout = 50, type = "oneshot" })
  end
end

-- Lean on the terminal tag from default/hypr/apps/terminals.lua so there's one
-- definition of what counts as a terminal. Dynamic tags carry a trailing "*".
local function active_window_is_terminal()
  local window = hl.get_active_window()
  if not window then
    return false
  end

  for _, tag in ipairs(window.tags or {}) do
    if tag:gsub("%*$", "") == "terminal" then
      return true
    end
  end

  return false
end

local function universal_clipboard_shortcut(default_mods, default_key, terminal_mods, terminal_key)
  return function()
    if active_window_is_terminal() then
      send_shortcut_once(terminal_mods, terminal_key)()
    else
      send_shortcut_once(default_mods, default_key)()
    end
  end
end

-- What the clipboard history sends after it has put an entry back on the
-- clipboard (karchy-clipboard-paste-keys, through `hyprctl eval`): the paste
-- keys of the focused window, the same as Universal copy's pair. No key is held
-- when it runs, so nothing merges into the chord.
function o.clipboard_paste()
  universal_clipboard_shortcut("CTRL", "V", "CTRL SHIFT", "V")()
end

o.bind_group("Clipboard")
o.bind("SUPER + A", "Select all", send_shortcut_once("CTRL", "A"))
o.bind("SUPER + C", "Universal copy", universal_clipboard_shortcut("CTRL", "C", "CTRL SHIFT", "C"))
o.bind("SUPER + X", "Universal cut", send_shortcut_once("CTRL", "X"))
-- The history is on Super+V, as Win+V, and on Super+Ctrl+V, Omarchy's key
-- for it (D-167). Pasting is Ctrl+V, or Ctrl+Shift+V in a terminal.
o.bind("SUPER + V", "Clipboard manager", { panel = "karchy.clipboard" })
o.bind("SUPER + CTRL + V", "Clipboard manager", { panel = "karchy.clipboard" })
