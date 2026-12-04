-- Halves and quarters on a floating workspace (D-165, D-277;
-- docs/components.md, "Window modes"). Loaded by karchy/hypr/bindings.lua.
--
-- Super and the arrows put the window on a half or a quarter of its monitor,
-- as on Windows. On a tiling workspace Super+Left and Super+Right move the
-- focus, so each carries two actions and each acts on its own kind of
-- workspace; Super+Up and Super+Down maximize and minimize there (D-310).
--
--   - A window that is not on a half goes to the half Super+Left or
--     Super+Right points at. Super+Up maximizes it; Super+Down minimizes it.
--   - A window on the left half, Super+Right: back to the place and size it
--     had before (and the other way round). One more press snaps it right.
--   - A window on the left half, Super+Left: to the right half of the monitor
--     on the left, if there is one, and so on across the monitors.
--   - A window on the left half, Super+Up: the top-left quarter; Super+Down:
--     the bottom-left quarter.
--   - A window on the top-left quarter, Super+Up: maximized; Super+Down: back
--     to the left half; Super+Right: the top-right quarter; Super+Left: the
--     top-right quarter of the monitor on the left. The bottom quarters the
--     same way down: Super+Up brings the half back, Super+Down minimizes.
--   - A maximized window goes straight to the half Super+Left or Super+Right
--     points at; Super+Down brings it back to where it was maximized from.
--
-- A half is the tile a tiling workspace would give one of two windows: the
-- same gaps to the screen edge, the bar and the other half. A quarter is the
-- half split in two the same way.
--
-- Whether a window is on a half or a quarter is read from where it is, never
-- remembered, so a window dragged or resized by hand is simply no longer on
-- one. What is remembered is the place and size from before the snap, in a
-- tag on the window: it goes with the window, and survives a config reload.
-- A window dragged by its title bar or with Super gets that size back as
-- the drag starts, and a window dropped with the pointer at a screen edge or
-- corner goes on that half or quarter, or is maximized at the top (D-312).
-- The titlebar plugin follows the drag, draws where the window will go and
-- asks o.drag_snap, below, for the box and the snap, so the zones are worked
-- out here only.
--
-- The bar docks while a window on its monitor is maximized and floats again
-- afterwards, which moves the top of the usable area by the bar's margin. A
-- window on a half or a quarter follows: it is fitted again a moment after a
-- window enters or leaves maximized (the end of this file).

require("default.hypr.helpers")
local workspace_modes = require("default.hypr.workspace-modes")

-- The place and size from before the first snap, from the corner of the
-- window's monitor, so it stays right when the window is carried to another
-- monitor or floats again on one (D-275).
local BEFORE = "karchy-before-snap-at-"
local OPPOSITE = { l = "r", r = "l" }
-- The halves and quarters: the side, then "t" or "b" for a quarter.
local ZONES = { "l", "r", "lt", "lb", "rt", "rb" }
-- A window may round the size it is given (a terminal, to whole cells).
local CLOSE = 2
-- How far the top of a half moves when the bar docks or floats: its margin
-- to the screen edge, with room to spare. The middle of the screen, where
-- quarters meet, moves half as far. The other edges stay.
local BAR_SHIFT = 8
-- The bar is the shell's surface and answers a maximize a moment later, and
-- Hyprland has no event for the area it reserves. Milliseconds.
local BAR_SETTLES = 150

local function sides(key)
  local value = hl.get_config(key)
  if type(value) ~= "table" then
    value = tonumber(value) or 0
    return { left = value, right = value, top = value, bottom = value }
  end
  return value
end

-- A half or quarter of a monitor, as the box of the window itself: inside its
-- border and below its titlebar, when it has karchy's.
local function zone_box(monitor, zone, window)
  local area = workspace_modes.work_area(monitor)
  if not area then
    return nil
  end

  local side, part = zone:sub(1, 1), zone:sub(2, 2)
  local outer, inner = sides("general.gaps_out"), sides("general.gaps_in")
  local border = tonumber(hl.get_config("general.border_size")) or 0
  local titlebar = workspace_modes.titlebar_height(window)
  local middle = area.x + area.w // 2
  local center = area.y + area.h // 2

  local from = side == "l" and area.x + outer.left or middle + inner.left
  local to = side == "l" and middle - inner.right or area.x + area.w - outer.right
  local top, bottom = area.y + outer.top, area.y + area.h - outer.bottom
  if part == "t" then
    bottom = center - inner.bottom
  elseif part == "b" then
    top = center + inner.top
  end

  return {
    x = from + border,
    y = top + titlebar + border,
    w = to - from - 2 * border,
    h = bottom - top - titlebar - 2 * border,
  }
end

local function close_to(a, b, slack)
  return math.abs(a - b) <= (slack or CLOSE)
end

-- The size of a half or a quarter, whichever way the bar stood when it was
-- given.
local function zone_sized(window)
  for _, zone in ipairs({ "l", "lt", "lb" }) do
    local box = zone_box(window.monitor, zone, window)
    if box and close_to(window.size.x, box.w) and close_to(window.size.y, box.h, BAR_SHIFT) then
      return true
    end
  end
  return false
end

-- An app may round its size, never its place, and the middle of the screen
-- moves by only a couple of pixels when the bar docks.
local function exactly(window, box)
  return close_to(window.at.x, box.x, 0) and close_to(window.at.y, box.y, 0)
    and close_to(window.size.x, box.w) and close_to(window.size.y, box.h)
end

-- The half or quarter the window is on, and its box: its left and right
-- edges are the zone's, and its top and bottom are where the bar leaves them
-- or left them.
local function zone_of(window)
  for _, zone in ipairs(ZONES) do
    local box = zone_box(window.monitor, zone, window)
    local bottom_slack = zone:sub(2, 2) == "t" and BAR_SHIFT or CLOSE
    if box
      and close_to(window.at.x, box.x)
      and close_to(window.size.x, box.w)
      and close_to(window.at.y + window.size.y, box.y + box.h, bottom_slack)
      and close_to(window.at.y, box.y, BAR_SHIFT)
    then
      return zone, box
    end
  end
  return nil
end

-- The place and size from before the snap, kept in a tag on the window
-- (workspace-modes.lua keeps the tag).
local function before_tag(window)
  return workspace_modes.read_box(window, BEFORE) ~= nil
end

local function corner(window)
  local monitor = window.monitor
  return monitor and monitor.x or 0, monitor and monitor.y or 0
end

local function before(window)
  local box = workspace_modes.read_box(window, BEFORE)
  if box then
    local x, y = corner(window)
    box.x, box.y = box.x + x, box.y + y
  end
  return box
end

local function forget(window)
  workspace_modes.forget_box(window, BEFORE)
end

local function remember(window, box)
  local x, y = corner(window)
  workspace_modes.keep_box(window, BEFORE, { x = box.x - x, y = box.y - y, w = box.w, h = box.h })
end

-- Hyprland resizes a floating window around its middle, so the place is set
-- after the size: the box's, or the corner the window has now. The app is
-- given the size its box has with each edge rounded half a pixel away from
-- zero, and a resize by an odd number of pixels leaves the window half a pixel
-- off: left of or above zero, that would make it a pixel bigger, so the
-- keyboard and a drag would give a half different sizes. The window is first
-- moved to where the resize leaves it on its place (the half pixel to the
-- right and below), whatever the place it starts from.
local function put(window, box, keep_place)
  local x, y = box.x, box.y
  if keep_place then
    x, y = window.at.x, window.at.y
  end

  local grow_x, grow_y = box.w - window.size.x, box.h - window.size.y
  hl.dispatch(hl.dsp.window.move({ x = x + (grow_x + 1) // 2, y = y + (grow_y + 1) // 2, relative = false, window = window }))
  hl.dispatch(hl.dsp.window.resize({ x = box.w, y = box.h, relative = false, window = window }))
  hl.dispatch(hl.dsp.window.move({ x = x, y = y, relative = false, window = window }))
end

local function on_floating_workspace(window)
  local workspace = (window and window.workspace) or hl.get_active_workspace()
  return workspace ~= nil and workspace_modes.floating_workspace(workspace.id)
end

-- An app window on a floating workspace. A dialog keeps the size its app
-- gave it, a pinned window its place, a fullscreen one the screen.
local function snappable(window)
  if not (window and window.mapped and window.floating) or window.pinned then
    return false
  end
  if (window.fullscreen or 0) > 1 or o.window_tagged(window, o.DIALOG_TAG) then
    return false
  end

  return window.workspace ~= nil and workspace_modes.floating_workspace(window.workspace.id)
end

-- Gives a window the place and size it had before it was snapped. One that
-- was dragged off its half and still has the half's size gets the size back
-- where it is now. Returns whether there was anything to give back; a window
-- resized by hand since has its own size, and only loses the tag.
local function restore(window)
  local box = before(window)
  if not box then
    return false
  end

  local on_zone = zone_of(window) ~= nil
  local snapped_size = on_zone or zone_sized(window)

  forget(window)
  if not snapped_size then
    return false
  end

  put(window, box, not on_zone)
  return true
end

-- Puts the window on a half or quarter of its monitor, keeping what it had
-- before the first snap: a window dragged off a zone and snapped again keeps
-- that, one given a size by hand since is remembered as it is.
local function snap_to(window, zone)
  local box = zone_box(window.monitor, zone, window)
  if not box then
    return
  end

  if not before(window) or not zone_sized(window) then
    remember(window, { x = window.at.x, y = window.at.y, w = window.size.x, h = window.size.y })
  end
  put(window, box)
end

-- On to the next monitor that way, onto the zone it enters by: from a left
-- half or quarter, the right one of the monitor on the left.
local function to_next_monitor(window, direction, zone)
  local selector = "address:" .. window.address
  local from, target = window.monitor, hl.get_monitor(direction)
  if not (from and target) or target.name == from.name then
    return
  end

  hl.dispatch(hl.dsp.window.move({ monitor = target.name, window = selector }))
  window = hl.get_window(selector)
  local workspace = window and window.workspace
  if not workspace or not workspace_modes.floating_workspace(workspace.id) then
    -- A tiling workspace tiles it; there is no zone to keep.
    if window then
      forget(window)
    end
    return
  end

  -- The place from before the snap is kept from the monitor's corner, so it
  -- is on this monitor now without being moved.
  local box = zone_box(target, OPPOSITE[direction] .. zone:sub(2, 2), window)
  if box then
    put(window, box)
  end
end

local function snap(direction)
  local window = hl.get_active_window()
  if not snappable(window) then
    return
  end

  -- A maximized window goes straight to the half the arrow points at, as on
  -- Windows, whatever it was before it was maximized; what it comes back to
  -- later is the size it had before it was snapped or maximized.
  local zone = nil
  if (window.fullscreen or 0) == 1 then
    local selector = "address:" .. window.address
    hl.dispatch(hl.dsp.window.fullscreen({ mode = "maximized", action = "unset", window = selector }))
    window = hl.get_window(selector)
    if not window then
      return
    end
  else
    zone = zone_of(window)
  end

  local side, part = zone and zone:sub(1, 1), zone and zone:sub(2, 2)

  if side == direction then
    to_next_monitor(window, direction, zone)
  elseif side and part ~= "" then
    -- From a quarter, the quarter beside it.
    put(window, zone_box(window.monitor, direction .. part, window))
  elseif side then
    restore(window)
  else
    snap_to(window, direction)
  end
end

function o.snap_window(direction)
  local function action()
    snap(direction)
  end

  o.bind_expressions[action] = string.format("o.snap_window(%q)", direction)
  return action
end

-- An action that belongs to tiling workspaces, for a key that does something
-- else on a floating one.
function o.on_tiling_workspace(dispatcher, expression)
  local function action()
    if on_floating_workspace(hl.get_active_window()) then
      return
    end
    hl.dispatch(dispatcher)
  end

  o.bind_expressions[action] = expression
  return action
end

-- Carries a window to the monitor that way, the same there (D-311).
local function carry_to_monitor(window, direction)
  local from, target = window.monitor, hl.get_monitor(direction)
  if not (from and target) or target.name == from.name then
    return
  end

  local floating_here = on_floating_workspace(window)
  local normal = (window.fullscreen or 0) == 0 and window.floating and window.at and window.size
  local zone = normal and snappable(window) and zone_of(window)
  local box = normal and { x = window.at.x - (from.x or 0), y = window.at.y - (from.y or 0), w = window.size.x, h = window.size.y }

  local selector = "address:" .. window.address
  hl.dispatch(hl.dsp.window.move({ monitor = target.name, window = selector }))
  window = hl.get_window(selector)
  local workspace = window and window.workspace
  if floating_here and (not workspace or not workspace_modes.floating_workspace(workspace.id)) then
    -- A tiling workspace tiles it; there is no zone to keep.
    if window then
      forget(window)
    end
    return
  end

  if not window then
    return
  end
  if zone then
    put(window, zone_box(target, zone, window))
  elseif box then
    workspace_modes.fit(window, box)
  end
end

-- Super+Shift and an arrow on a tiling workspace swap the window with the
-- one that way; with no window that way, the window goes on to the monitor
-- that way instead, as the focus does (D-278). Hyprland's swap already
-- reaches a window on the next monitor; it answers "not_found" when there is
-- none to swap with. On a floating workspace the keys move the window to the
-- next monitor (o.move_to_monitor, D-311).
function o.swap_window(direction)
  local function action()
    local active = hl.get_active_window()
    if on_floating_workspace(active) then
      return
    end

    -- A window floated on a tiling workspace has no tiles to swap with: the
    -- keys carry it to the monitor that way, as on a floating workspace.
    if active and active.mapped and active.floating then
      carry_to_monitor(active, direction)
      return
    end

    local result = hl.dispatch(hl.dsp.window.swap({ direction = direction }))
    if type(result) ~= "table" or result.ok ~= false or result.code ~= "not_found" then
      return
    end

    local window = hl.get_active_window()
    if not (window and window.mapped) or window.floating then
      return
    end

    local target = hl.get_monitor(direction)
    if target and window.monitor and target.name ~= window.monitor.name then
      hl.dispatch(hl.dsp.window.move({ monitor = target.name, window = "address:" .. window.address }))
    end
  end

  o.bind_expressions[action] = string.format("o.swap_window(%q)", direction)
  return action
end

-- Super+Shift and an arrow on a floating workspace, as on Windows: the
-- window goes to the monitor that way and is the same there. A half or a
-- quarter is the same half or quarter, a maximized window stays maximized,
-- and any other window keeps its place from the monitor's corner, made to fit
-- inside the monitor (D-311). On a monitor whose workspace tiles, a window
-- the floating workspace floated tiles; one floated by hand on a tiling
-- workspace stays floating wherever it goes.
-- On a tiling workspace the keys swap instead (o.swap_window).
function o.move_to_monitor(direction)
  local function action()
    local window = hl.get_active_window()
    if not (window and window.mapped) or not on_floating_workspace(window) then
      return
    end

    carry_to_monitor(window, direction)
  end

  o.bind_expressions[action] = string.format("o.move_to_monitor(%q)", direction)
  return action
end

-- The drag of a window, for the titlebar plugin (D-312). It names the zone
-- under the pointer ("max", "l", "r", "lt", "lb", "rt", "rb") and the
-- monitor; this answers with what to do:
--   begin    a window is being moved, any window on any workspace, and the
--            third argument is its box ("x y w h") before the pointer moved
--            it. Until the drag ends, a move to another workspace doesn't
--            arrange it (workspace-modes.lua): a floating window carried onto
--            a monitor whose workspace tiles is tiled when it is let go.
--   start    the first motion of a floating window's drag: a window on a half
--            or a quarter, or still of its size, gets the size it had before
--            the snap, where it is (the plugin then puts it back under the
--            pointer). Returns "restored" when it did. The place and size it
--            had before the snap, or else the ones it had as the drag began,
--            are what a drop remembers, as on Windows: Super+Down gives them
--            back.
--   preview  where the window would go, as "x y w h" of its frame (the
--            titlebar and the border with it), or nothing where it would not
--            be snapped: a dialog, a monitor whose workspace tiles.
--   drop     the window was let go there: snapped, or maximized.
--   end      the drag is over, after any drop; the window may have closed.
local function frame(window, box)
  local border = tonumber(hl.get_config("general.border_size")) or 0
  local titlebar = workspace_modes.titlebar_height(window)
  return string.format("%d %d %d %d", box.x - border, box.y - titlebar - border, box.w + 2 * border, box.h + titlebar + 2 * border)
end

local function monitor_named(name)
  local monitor = name and name ~= "" and hl.get_monitor(name)
  return monitor or nil
end

-- The workspace on screen on the monitor, and whether it floats.
local function floats_there(monitor)
  local workspace = monitor and monitor.active_workspace
  return workspace ~= nil and workspace_modes.floating_workspace(workspace.id)
end

-- Where each window being dragged was, by address, from its start to its
-- drop: from the corner of the monitor it started on, so a drop on another
-- monitor puts it there whether or not Hyprland has moved the window to that
-- monitor yet.
local drag_from = {}
-- The window as each drag began, by address: its box before the pointer moved
-- it, and its monitor then.
local drag_began = {}

local function drag_begin(window, text)
  workspace_modes.drag_began(window.address)
  -- The bar opens no tooltip while the pointer carries a window over it.
  hl.exec_cmd("karchy-shell -q karchy.bar windowDragStarted")
  local x, y, w, h = tostring(text):match("^(%-?%d+) (%-?%d+) (%d+) (%d+)$")
  drag_began[window.address] = x and {
    monitor = window.monitor,
    at = { x = tonumber(x), y = tonumber(y) },
    size = { x = tonumber(w), y = tonumber(h) },
    tags = window.tags,
  } or nil
end

local function drag_end(address)
  drag_from[address] = nil
  drag_began[address] = nil
  workspace_modes.drag_ended(address)
  hl.exec_cmd("karchy-shell -q karchy.bar windowDragEnded")
end

local function drag_start(window)
  drag_from[window.address] = nil
  if not snappable(window) or (window.fullscreen or 0) ~= 0 then
    return nil
  end

  -- Where the window was as the drag began; without word of it, where it is
  -- (one step of the pointer on).
  local began = drag_began[window.address] or window
  local box = before(window)
  local snapped_size = box ~= nil and (zone_of(began) ~= nil or zone_sized(began))
  local from = snapped_size and box or { x = began.at.x, y = began.at.y, w = began.size.x, h = began.size.y }
  local x, y = corner(began)
  drag_from[window.address] = { x = from.x - x, y = from.y - y, w = from.w, h = from.h }
  if not box then
    return nil
  end

  forget(window)
  if not snapped_size then
    return nil
  end

  hl.dispatch(hl.dsp.window.resize({ x = box.w, y = box.h, relative = false, window = window }))
  return "restored"
end

local function drag_preview(window, zone, monitor)
  if not (snappable(window) and floats_there(monitor)) then
    return nil
  end

  if zone == "max" then
    local area = workspace_modes.work_area(monitor)
    if not area then
      return nil
    end
    -- Hyprland maximizes a floating window inside float_gaps, or gaps_out
    -- when a side of it is below 0.
    local outer = sides("general.float_gaps")
    if outer.left < 0 or outer.right < 0 or outer.top < 0 or outer.bottom < 0 then
      outer = sides("general.gaps_out")
    end
    return string.format("%d %d %d %d", area.x + outer.left, area.y + outer.top,
      area.w - outer.left - outer.right, area.h - outer.top - outer.bottom)
  end

  local box = zone_box(monitor, zone, window)
  return box and frame(window, box) or nil
end

local function drag_drop(window, zone, monitor)
  if not (snappable(window) and floats_there(monitor)) then
    return nil
  end

  local selector = "address:" .. window.address
  local from = drag_from[window.address]
  drag_from[window.address] = nil
  -- The place from before goes along to the monitor it is dropped on, from
  -- the monitor's corner.
  if from then
    from = { x = from.x + (monitor.x or 0), y = from.y + (monitor.y or 0), w = from.w, h = from.h }
  end
  if window.monitor and window.monitor.name ~= monitor.name then
    hl.dispatch(hl.dsp.window.move({ monitor = monitor.name, window = selector }))
    window = hl.get_window(selector)
    if not (window and snappable(window)) then
      return nil
    end
  end

  if zone == "max" then
    -- Hyprland gives a maximized window back the box it had as it was
    -- maximized: the one from before the drag. The drop comes while Hyprland
    -- is still ending the drag, which sets the box again, so this waits for
    -- it to finish.
    hl.timer(function()
      local dropped = hl.get_window(selector)
      if not (dropped and dropped.mapped) then
        return
      end
      if from then
        put(dropped, from)
      end
      hl.dispatch(hl.dsp.window.fullscreen({ mode = "maximized", action = "set", window = selector }))
    end, { timeout = 1, type = "oneshot" })
    return "snapped"
  end

  if not from then
    snap_to(window, zone)
    return "snapped"
  end

  local box = zone_box(window.monitor, zone, window)
  if not box then
    return nil
  end
  remember(window, from)
  put(window, box)
  return "snapped"
end

local DRAG_ZONES = { max = true, l = true, r = true, lt = true, lb = true, rt = true, rb = true }

function o.drag_snap(verb, address, zone, monitor_name)
  local window = hl.get_window("address:" .. tostring(address))
  if verb == "end" then
    drag_end(window and window.address or tostring(address))
    return nil
  end
  if not (window and window.mapped) then
    return nil
  end

  if verb == "begin" then
    drag_begin(window, zone)
    return nil
  elseif verb == "start" then
    return drag_start(window)
  end

  local monitor = monitor_named(monitor_name)
  if not (monitor and DRAG_ZONES[zone]) then
    return nil
  end
  if verb == "preview" then
    return drag_preview(window, zone, monitor)
  elseif verb == "drop" then
    return drag_drop(window, zone, monitor)
  end
  return nil
end

local function minimize(window)
  hl.exec_cmd("karchy-hyprland-window-minimize " .. window.address)
end

-- Super+Up, as on Windows: on a floating workspace a window on a half goes
-- to the top quarter of it and one on a bottom quarter back to the half;
-- anything else is maximized, on a tiling workspace too (D-310).
function o.window_up()
  local window = hl.get_active_window()
  if not (window and window.mapped) or (window.fullscreen or 0) ~= 0 then
    return
  end

  local zone = snappable(window) and zone_of(window)
  if zone and #zone == 1 then
    put(window, zone_box(window.monitor, zone .. "t", window))
  elseif zone and zone:sub(2, 2) == "b" then
    put(window, zone_box(window.monitor, zone:sub(1, 1), window))
  else
    hl.dispatch(hl.dsp.window.fullscreen({ mode = "maximized", action = "set" }))
  end
end

o.bind_expressions[o.window_up] = "o.window_up()"

-- Super+Down, as on Windows: a maximized window comes back to its size and
-- anything else is minimized, on every workspace (D-310). On a floating
-- workspace a window on a half goes to the bottom quarter of it, one on a top
-- quarter back to the half, and one dragged off its half gets the size it had
-- before. `karchy-hyprland-window-minimize --down` runs this too.
function o.window_down()
  local window = hl.get_active_window()
  if not (window and window.mapped) then
    return
  end

  if (window.fullscreen or 0) ~= 0 then
    hl.dispatch(hl.dsp.window.fullscreen({ mode = "maximized", action = "unset" }))
    return
  end

  local zone = snappable(window) and zone_of(window)
  if zone and #zone == 1 then
    put(window, zone_box(window.monitor, zone .. "b", window))
  elseif zone and zone:sub(2, 2) == "t" then
    put(window, zone_box(window.monitor, zone:sub(1, 1), window))
  elseif zone or not (snappable(window) and restore(window)) then
    minimize(window)
  end
end

o.bind_commands[o.window_down] = "karchy-hyprland-window-minimize --down"

-- The bar has docked or floats again once a window entered or left
-- maximized: the windows on a half or quarter of that workspace take it as it
-- now is. One short timer per such change; nothing runs in between.
hl.on("window.fullscreen", function(window)
  local workspace = window and window.workspace
  if not (workspace and workspace_modes.floating_workspace(workspace.id)) then
    return
  end

  local id = tostring(workspace.id)
  hl.timer(function()
    for _, other in ipairs(hl.get_workspace_windows(id)) do
      if (other.fullscreen or 0) == 0 and before_tag(other) and snappable(other) then
        local zone, box = zone_of(other)
        if zone and not exactly(other, box) then
          put(other, box)
        end
      end
    end
  end, { timeout = BAR_SETTLES, type = "oneshot" })
end)
