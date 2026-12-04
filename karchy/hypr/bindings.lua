-- karchy's default keybindings: docs/keybindings.md (D-17, D-134). Media,
-- volume, brightness and the universal clipboard come from Omarchy's
-- default/hypr/bindings/{media,clipboard}.lua, loaded by karchy/hypr/init.lua.
--
-- A new default is one o.bind line here, under the o.bind_group it belongs
-- to: o.bind(keys, name, what it runs). The name is the action's identity in
-- Settings › Keybindings, where the line appears by itself, so give each
-- action its own. People change these in Settings or in their
-- ~/.config/hypr/bindings.lua, never here.

o.bind_group("Windows")
o.bind("ALT + F4", "Close window", hl.dsp.window.close())
o.bind("SUPER + W", "Close window", hl.dsp.window.close())
-- Super+Up maximizes and Super+Down restores or minimizes, on every
-- workspace (D-310). Super+Left and Super+Right move the focus on a tiling
-- workspace and put the window on a half of the screen on a floating one, as
-- on Windows (snap.lua, D-165): two actions on each key, each for its kind of
-- workspace. On a half, Super+Up and Super+Down make a quarter (D-277).
require("default.hypr.snap")
o.bind("SUPER + UP", "Maximize window", o.window_up)
o.bind("SUPER + DOWN", "Restore window, or minimize it", o.window_down)
o.bind("SUPER + LEFT", "Focus on left window", o.on_tiling_workspace(hl.dsp.focus({ direction = "l" }), 'hl.dsp.focus({ direction = "l" })'))
o.bind("SUPER + LEFT", "Snap window to the left half", o.snap_window("l"))
o.bind("SUPER + RIGHT", "Focus on right window", o.on_tiling_workspace(hl.dsp.focus({ direction = "r" }), 'hl.dsp.focus({ direction = "r" })'))
o.bind("SUPER + RIGHT", "Snap window to the right half", o.snap_window("r"))
-- Super+Shift and the arrows swap tiles on a tiling workspace, and a tile
-- with nothing to swap with goes on to the monitor that way (D-278). On a
-- floating workspace they move the window to the monitor that way, as on
-- Windows, keeping its half or quarter (D-311).
o.bind("SUPER + SHIFT + LEFT", "Swap window to the left", o.swap_window("l"))
o.bind("SUPER + SHIFT + LEFT", "Move window to left monitor", o.move_to_monitor("l"))
o.bind("SUPER + SHIFT + RIGHT", "Swap window to the right", o.swap_window("r"))
o.bind("SUPER + SHIFT + RIGHT", "Move window to right monitor", o.move_to_monitor("r"))
o.bind("SUPER + SHIFT + UP", "Swap window up", o.swap_window("u"))
o.bind("SUPER + SHIFT + UP", "Move window to up monitor", o.move_to_monitor("u"))
o.bind("SUPER + SHIFT + DOWN", "Swap window down", o.swap_window("d"))
o.bind("SUPER + SHIFT + DOWN", "Move window to down monitor", o.move_to_monitor("d"))
-- A tiled window floats where it last floated, at the size it had then; one
-- that never floated, at a comfortable size in the middle of the screen, as
-- windows on a floating workspace open (D-275).
local function toggle_floating()
  local window = hl.get_active_window()
  if not window then
    return
  end
  local workspace_modes = require("default.hypr.workspace-modes")
  local tiled = not window.floating
  if not tiled then
    workspace_modes.remember_floating(window)
  end
  hl.dispatch(hl.dsp.window.float({ action = "toggle" }))
  if tiled then
    workspace_modes.place(window)
  end
end
o.bind_expressions[toggle_floating] = 'hl.dsp.window.float({ action = "toggle" })'
o.bind("SUPER + T", "Toggle window floating/tiling", toggle_floating)
o.bind("SUPER + M", "Minimize all windows", "karchy-hyprland-window-minimize --all")
o.bind("SUPER + SHIFT + M", "Restore minimized windows", "karchy-hyprland-window-restore --all")
o.bind("SUPER + F", "Full screen", hl.dsp.window.fullscreen({ mode = "fullscreen" }))
-- Narrower makes the window narrower wherever it sits. A tiled window against
-- the right (or bottom) edge is resized by moving the split on its other side,
-- which Hyprland moves the same way for either sign: there the sign turns.
local function resize_by(dx, dy)
  local function resize()
    local x, y = dx, dy
    local window = hl.get_active_window()
    if window and not window.floating and window.at and window.size then
      local area = require("default.hypr.workspace-modes").work_area(window.monitor)
      if area then
        -- Within the outer gap of an edge (gaps are far under 48 px).
        local edge = 48
        local right = area.x + area.w - (window.at.x + window.size.x) <= edge
        local left = window.at.x - area.x <= edge
        local bottom = area.y + area.h - (window.at.y + window.size.y) <= edge
        local top = window.at.y - area.y <= edge
        if right and not left then x = -x end
        if bottom and not top then y = -y end
      end
    end
    hl.dispatch(hl.dsp.window.resize({ x = x, y = y, relative = true }))
  end
  o.bind_expressions[resize] = "hl.dsp.window.resize({ x = " .. dx .. ", y = " .. dy .. ", relative = true })"
  return resize
end
o.bind("SUPER + code:20", "Make window narrower", resize_by(-100, 0))
o.bind("SUPER + code:21", "Make window wider", resize_by(100, 0))
o.bind("SUPER + SHIFT + code:20", "Make window shorter", resize_by(0, -100))
o.bind("SUPER + SHIFT + code:21", "Make window taller", resize_by(0, 100))
o.bind("SUPER + mouse:272", "Move window", hl.dsp.window.drag(), { mouse = true })
o.bind("SUPER + mouse:273", "Resize window", hl.dsp.window.resize(), { mouse = true })
-- Alt+Tab goes to the window used before this one, and further back while Alt
-- stays down; letting go of Alt switches, Alt+Escape stays (window-switch.lua).
-- A floating window that gets the keyboard is raised by stacking.lua, so the
-- chords no longer carry Omarchy's second bind, which raised it.
require("default.hypr.window-switch")
o.bind("ALT + TAB", "Focus on next window", o.switch_window(1))
o.bind("ALT + SHIFT + TAB", "Focus on previous window", o.switch_window(-1))
o.bind("ALT + ESCAPE", "Cancel window switch", o.cancel_window_switch())

-- Per-monitor blocks of 10 (D-13 in the audit)
o.bind_group("Workspaces and monitors")
for workspace = 1, 10 do
  local key = "code:" .. tostring(workspace + 9)
  o.bind("SUPER + " .. key, "Switch to workspace " .. workspace, o.workspaces.focus(workspace))
  o.bind("SUPER + SHIFT + " .. key, "Move window to workspace " .. workspace, o.workspaces.move_window(workspace))
end
-- Super+Tab shows the workspace's windows and the monitor's workspaces, as
-- Win+Tab opens Task View; the next and previous workspace are Windows'
-- virtual-desktop keys (D-316).
o.bind("SUPER + TAB", "Workspace overview", { panel = "karchy.overview" })
o.bind("SUPER + CTRL + RIGHT", "Next workspace", hl.dsp.focus({ workspace = "m+1" }))
o.bind("SUPER + CTRL + LEFT", "Previous workspace", hl.dsp.focus({ workspace = "m-1" }))
o.bind("SUPER + mouse_down", "Scroll active workspace forward", hl.dsp.focus({ workspace = "m+1" }))
o.bind("SUPER + mouse_up", "Scroll active workspace backward", hl.dsp.focus({ workspace = "m-1" }))
o.bind("SUPER + grave", "Toggle drop-down terminal", hl.dsp.workspace.toggle_special("qconsole"))
o.bind("CTRL + ALT + TAB", "Focus on next monitor", hl.dsp.focus({ monitor = "+1" }))
-- Ctrl+Alt+P (the project picker) comes with its package, karchy-project-picker
-- (/usr/share/karchy/hypr.d, loaded by karchy/hypr/init.lua).

o.bind_group("Shell and system")
o.bind("SUPER + SPACE", "Menu", { menu = "root" })
o.bind("SUPER + L", "Lock", "karchy-system-lock")
o.bind("SUPER + ESCAPE", "Power menu", { menu = "system" })
o.bind("XF86PowerOff", "Power menu", { menu = "system" }, { locked = true })
-- The kernel turns the radios off or on for this key; karchy-airplane shows
-- the result, and toggles only on a kernel that doesn't (D-68).
o.bind("XF86RFKill", "Airplane mode", "karchy-airplane key", { locked = true })
o.bind("SUPER + K", "Keybindings", "karchy-settings keybindings")
o.bind("SUPER + CTRL + R", "Set reminder", "karchy-reminder -i")
o.bind("SUPER + comma", "Dismiss last notification", { ipc = "notifications.dismissOne" })
o.bind("SUPER + SHIFT + comma", "Dismiss all notifications", { ipc = "notifications.dismissAll" })
o.bind("SUPER + SHIFT + ALT + comma", "Open notification history", { ipc = "notificationHistory.open" })
-- Mission Center is a shipped app that may have been removed; btop is core.
o.bind("CTRL + SHIFT + ESCAPE", "Task manager",
  "command -v missioncenter >/dev/null && karchy-launch-or-focus io.missioncenter.MissionCenter missioncenter || karchy-launch-or-focus-tui btop")

-- The magnifier's keys are Windows' with Ctrl added (D-341): Win+Plus and
-- Win+Minus resize a window here and Win+Esc is the power menu. Zooming in
-- turns it on; code:21 is the key with = and +, code:20 the one with -.
require("default.hypr.accessibility")
o.bind_group("Accessibility")
o.bind("SUPER + CTRL + code:21", "Magnifier zoom in", o.magnifier_in)
o.bind("SUPER + CTRL + code:20", "Magnifier zoom out", o.magnifier_out)
o.bind("SUPER + CTRL + ESCAPE", "Magnifier off", o.magnifier_off)

o.bind_group("Apps")
o.bind("SUPER + RETURN", "Terminal", o.launch_terminal())
o.bind("SUPER + E", "File manager", "karchy-launch-files")

-- Omasnap, D-34
o.bind_group("Capture")
o.bind("PRINT", "Screenshot", "karchy-capture-screenshot")
o.bind("SUPER + SHIFT + S", "Screenshot region", "karchy-capture-screenshot region")
o.bind("ALT + PRINT", "Screen recording", "karchy-capture-screenrecording --stop-recording || karchy-capture-screenrecording")

o.bind_group("Laptop lid")
o.bind("switch:on:Lid Switch", nil, "karchy-system-lid-close", { locked = true })
o.bind("switch:off:Lid Switch", nil, "karchy-hyprland-monitor-clamshell", { locked = true })

-- Touchpad: three-finger swipe switches workspace
hl.gesture({ fingers = 3, direction = "horizontal", action = "workspace" })
