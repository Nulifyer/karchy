-- The main display (D-236): karchy's real default/hypr/monitor-workspaces.lua
-- under a stand-in for Hyprland's `hl` holding monitors and workspaces. The
-- chosen main display takes workspaces 1-10 from the monitor that had them,
-- every window stays on the screen it was on, the bar's state file follows,
-- and the session starts on the main display.
--
--   lua tests/monitor-workspaces.lua        (from the checkout)

-- The checkout this file is in, not $KARCHY_PATH: on a karchy computer that
-- names the installed copy.
local repo = (arg and arg[0] or ""):match("^(.*)/tests/[^/]*$") or "."
package.path = repo .. "/?.lua;" .. package.path

local state = os.tmpname()
os.remove(state)
os.execute("mkdir -p " .. state .. "/karchy")
package.loaded["default.hypr.paths"] = { state_home = state }

local failed = 0
local function check(what, ok)
  if not ok then
    print("FAIL: " .. what)
    failed = failed + 1
  end
end

-- ---- the stand-in

local monitors, workspaces, handlers, focused, default_monitor
local timers -- when set, hl.timer callbacks wait here instead of running at once

local function monitor_of(name)
  for _, monitor in ipairs(monitors) do
    if monitor.name == name then
      return monitor
    end
  end
end

local function workspace_of(id)
  for _, workspace in ipairs(workspaces) do
    if workspace.id == id then
      return workspace
    end
  end
end

local function set_workspace(monitor, args)
  local workspace = workspace_of(tonumber(args.workspace))
  workspace.monitor = monitor
  monitor.active_workspace = workspace
end

-- Two LG monitors as on the desk this was written for: the 34" found first.
local function setup(rows)
  monitors = {
    { name = "DP-1", id = 0, description = "LG Electronics LG HDR WQHD 0x000691FD" },
    { name = "DP-3", id = 1, description = "LG Electronics 38GL950G #ASPjok0DoVjd" },
  }
  for _, monitor in ipairs(monitors) do
    monitor.is_mirror = false
    monitor.set_workspace = set_workspace
  end
  workspaces = {}
  for _, row in ipairs(rows) do
    local workspace = { id = row[1], name = tostring(row[1]), special = false, monitor = monitor_of(row[2]), windows = row[3] }
    workspaces[#workspaces + 1] = workspace
    if row[4] then
      workspace.monitor.active_workspace = workspace
    end
  end
  focused = monitors[2]
end

hl = {
  get_monitors = function() return monitors end,
  get_monitor = function(name) return monitor_of(name) end,
  get_active_monitor = function() return focused end,
  get_workspaces = function() return workspaces end,
  get_workspace = function(id) return workspace_of(tonumber(id)) end,
  get_active_window = function() return nil end,
  get_window = function() return nil end,
  get_active_workspace = function() return focused.active_workspace end,
  on = function(name, fn)
    handlers[name] = handlers[name] or {}
    table.insert(handlers[name], fn)
  end,
  timer = function(fn)
    if timers then
      timers[#timers + 1] = fn
    else
      fn()
    end
  end,
  config = function(config)
    if config.cursor and config.cursor.default_monitor then
      default_monitor = config.cursor.default_monitor
    end
  end,
  dsp = {
    workspace = {
      change_id = function(args) return { "change_id", args } end,
      move = function(args) return { "move", args } end,
    },
    focus = function(args) return { "focus", args } end,
    window = { move = function(args) return { "window_move", args } end },
  },
  dispatch = function(action)
    local kind, args = action[1], action[2]
    if kind == "change_id" then
      local workspace = workspace_of(tonumber(args.workspace))
      assert(not workspace_of(args.id), "change_id onto a taken id " .. args.id)
      workspace.id = args.id
      workspace.name = tostring(args.id)
    elseif kind == "move" then
      workspace_of(tonumber(args.workspace)).monitor = monitor_of(args.monitor)
    elseif kind == "focus" and args.monitor then
      focused = monitor_of(args.monitor)
    end
  end,
}
o = { bind_expressions = {}, shell_quote = function(text) return "'" .. text .. "'" end }

local function write(file, text)
  local handle = assert(io.open(state .. "/karchy/" .. file, "w"))
  handle:write(text)
  handle:close()
end

local function read(file)
  local handle = io.open(state .. "/karchy/" .. file, "r")
  if not handle then
    return ""
  end
  local text = handle:read("a")
  handle:close()
  return text
end

-- Load the module as a config load does: fresh, with the main display the
-- generated displays.lua names, then the event that follows the load.
local function load(main, event, output)
  handlers = {}
  package.loaded["default.hypr.monitor-workspaces"] = nil
  local M = require("default.hypr.monitor-workspaces")
  if main then
    M.set_main(main, output)
  end
  for _, fn in ipairs(handlers[event] or {}) do
    fn()
  end
  return M
end

-- What each monitor holds: "1:2 2:1" (id:windows), in id order.
local function held(name)
  local ids = {}
  for _, workspace in ipairs(workspaces) do
    if workspace.monitor and workspace.monitor.name == name then
      ids[#ids + 1] = workspace
    end
  end
  table.sort(ids, function(a, b) return a.id < b.id end)
  local parts = {}
  for _, workspace in ipairs(ids) do
    parts[#parts + 1] = workspace.id .. ":" .. workspace.windows
  end
  return table.concat(parts, " ")
end

local BLOCKS = "0\tDP-1\tLG Electronics LG HDR WQHD 0x000691FD\n1\tDP-3\tLG Electronics 38GL950G #ASPjok0DoVjd\n"
local MAIN = "LG Electronics 38GL950G #ASPjok0DoVjd"

-- ---- no main display chosen: nothing moves

write("monitor-workspaces", BLOCKS)
setup({ { 1, "DP-1", 2, true }, { 2, "DP-1", 1 }, { 11, "DP-3", 3, true }, { 13, "DP-3", 1 } })
load(nil, "config.reloaded")
check("without a main display the 34\" keeps 1-10: " .. held("DP-1"), held("DP-1") == "1:2 2:1")
check("without a main display the 38\" keeps 11-20: " .. held("DP-3"), held("DP-3") == "11:3 13:1")

-- ---- the 38" chosen: the two blocks swap, the windows stay where they are

load(MAIN, "config.reloaded")
check("the main display holds 1-10 with its own windows: " .. held("DP-3"), held("DP-3") == "1:3 3:1")
check("the other monitor holds 11-20 with its own windows: " .. held("DP-1"), held("DP-1") == "11:2 12:1")
check("each monitor still shows the workspace it showed",
  monitor_of("DP-3").active_workspace.id == 1 and monitor_of("DP-1").active_workspace.id == 11)
check("the bar's state file names the new blocks:\n" .. read("monitor-workspaces"),
  read("monitor-workspaces") == "0\tDP-3\t" .. MAIN .. "\n1\tDP-1\tLG Electronics LG HDR WQHD 0x000691FD\n")

-- ---- a reload with the same choice changes nothing

load(MAIN, "config.reloaded")
check("a second reload leaves the main display alone: " .. held("DP-3"), held("DP-3") == "1:3 3:1")
check("a second reload leaves the other alone: " .. held("DP-1"), held("DP-1") == "11:2 12:1")

-- ---- the choice dropped: the blocks stay where they are now

load(nil, "config.reloaded")
check("dropping the choice moves nothing: " .. held("DP-3"), held("DP-3") == "1:3 3:1")

-- ---- the session starts on the main display

write("monitor-workspaces", BLOCKS)
setup({ { 1, "DP-1", 0, true }, { 11, "DP-3", 0, true } })
focused = monitors[1]
load(MAIN, "hyprland.start")
check("the session starts on the main display: " .. focused.name, focused.name == "DP-3")
check("and its first workspace is 1: " .. held("DP-3"), held("DP-3") == "1:0")

-- ---- the pointer starts on the main display: Hyprland reads
-- cursor.default_monitor while the monitors connect, before hyprland.start

write("monitor-workspaces", BLOCKS)
default_monitor = nil
load(nil, "config.reloaded")
check("without a choice the pointer starts where 1-10 are: " .. tostring(default_monitor),
  default_monitor == "desc:LG Electronics LG HDR WQHD 0x000691FD")
load(MAIN, "config.reloaded")
check("the pointer starts on the chosen main display: " .. tostring(default_monitor),
  default_monitor == "desc:" .. MAIN)

-- ---- a main display that isn't plugged in changes nothing

write("monitor-workspaces", BLOCKS)
setup({ { 1, "DP-1", 2, true }, { 11, "DP-3", 3, true } })
load("Dell U2720Q ABC123", "config.reloaded")
check("an unplugged main display moves nothing: " .. held("DP-1"), held("DP-1") == "1:2")

-- ---- the overview's drop (D-315): a window to a slot of a monitor, not
-- followed; a workspace that didn't exist is made on that monitor

write("monitor-workspaces", BLOCKS)
setup({ { 1, "DP-1", 1, true }, { 11, "DP-3", 1, true } })
focused = monitor_of("DP-3")
local window = { address = "0xabc", tags = { "terminal*", "karchy-minimized-from-1" } }
local dispatched = {}
local saved_get_window, saved_dispatch = hl.get_window, hl.dispatch
hl.get_window = function(selector) return selector == "address:0xabc" and window or nil end
hl.dsp.window.tag = function(args) return { "tag", args } end
hl.dispatch = function(action)
  local kind, args = action[1], action[2]
  dispatched[#dispatched + 1] = kind
  if kind == "window_move" then
    -- Hyprland makes a missing workspace on the focused monitor.
    if not workspace_of(tonumber(args.workspace)) then
      workspaces[#workspaces + 1] = { id = tonumber(args.workspace), name = args.workspace, special = false, monitor = focused, windows = 0 }
    end
    check("a drop is not followed", args.follow == false)
    workspace_of(tonumber(args.workspace)).windows = workspace_of(tonumber(args.workspace)).windows + 1
  elseif kind == "tag" then
    check("only the minimized mark comes off: " .. args.tag, args.tag == "-karchy-minimized-from-1")
  else
    saved_dispatch(action)
  end
end
local M = load(nil, "config.reloaded")
M.move_window_to("0xabc", 4, "DP-1")()
check("the window is on DP-1's fourth workspace: " .. held("DP-1"), held("DP-1") == "1:1 4:1")
check("DP-3 is left as it was: " .. held("DP-3"), held("DP-3") == "11:1")
check("the focus stays: " .. focused.name, focused.name == "DP-3")
check("the minimized mark came off", table.concat(dispatched, " "):find("tag") ~= nil)
check("its expression replays it", o.bind_expressions[M.move_window_to("0xabc", 4, "DP-1")] == 'o.workspaces.move_window_to("0xabc", 4, "DP-1")')
hl.get_window, hl.dispatch = saved_get_window, saved_dispatch

-- ---- a workspace left without a monitor (its display was turned off): going
-- to it, or moving a window to it, brings it to the monitor whose block it is in

write("monitor-workspaces", BLOCKS)
setup({ { 1, "DP-1", 1, true }, { 2, "DP-1", 1 }, { 3, "DP-1", 1 }, { 11, "DP-3", 1, true } })
focused = monitor_of("DP-1")
monitor_of("DP-1").focused = true
workspace_of(2).monitor = nil
workspace_of(3).monitor = nil
M = load(nil, "config.reloaded")
M.focus(2)()
check("going to a workspace without a monitor brings it home: " .. held("DP-1"), held("DP-1") == "1:1 2:1")
local active = { address = "0xdef" }
hl.get_active_window = function() return active end
hl.dispatch = function(action)
  if action[1] ~= "window_move" then
    saved_dispatch(action)
  end
end
M.move_window(3)()
check("moving a window to one brings it home too: " .. held("DP-1"), held("DP-1") == "1:1 2:1 3:1")
hl.get_active_window = function() return nil end
hl.dispatch = saved_dispatch
monitor_of("DP-1").focused = nil

-- ---- two monitors that describe themselves alike (QEMU's two heads, no
-- serial): Settings keys the main one by its port (karchy-settings-displays)

local QEMU = "Red Hat Inc. QEMU Monitor"
write("monitor-workspaces", "0\tVirtual-1\t" .. QEMU .. "\n1\tVirtual-2\t" .. QEMU .. " #2\n")
setup({ { 1, "DP-1", 2, true }, { 11, "DP-3", 3, true } })
monitors[1].name, monitors[1].description = "Virtual-1", QEMU
monitors[2].name, monitors[2].description = "Virtual-2", QEMU
default_monitor = nil
load(nil, "config.reloaded")
check("the first twin holding 1-10 gets the pointer by its port: " .. tostring(default_monitor),
  default_monitor == "Virtual-1")
load(QEMU .. " (Virtual-2)", "config.reloaded", "Virtual-2")
check("the second twin chosen holds 1-10: " .. held("Virtual-2"), held("Virtual-2") == "1:3")
check("the first twin holds 11-20: " .. held("Virtual-1"), held("Virtual-1") == "11:2")
check("the pointer starts on the chosen twin, by its port: " .. tostring(default_monitor), default_monitor == "Virtual-2")
load(nil, "config.reloaded")
check("the second twin, now holding 1-10, gets the pointer by its port: " .. tostring(default_monitor),
  default_monitor == "Virtual-2")

-- ---- a dock that renumbers its ports puts another monitor on the main
-- twin's port: it isn't the main display, and the twin's rule isn't its own

local DELL = "Dell Inc. DELL U2720Q ABC123"
write("monitor-workspaces", "0\tVirtual-1\t" .. QEMU .. "\n1\tVirtual-2\t" .. QEMU .. " #2\n")
setup({ { 1, "DP-1", 2, true }, { 11, "DP-3", 3, true } })
monitors[1].name, monitors[1].description = "Virtual-1", QEMU
monitors[2].name, monitors[2].description = "Virtual-2", DELL
local M = load(QEMU .. " (Virtual-2)", "config.reloaded", "Virtual-2")
check("another monitor on the main twin's port doesn't take 1-10: " .. held("Virtual-2"), held("Virtual-2"):sub(1, 2) ~= "1:")
check("the twin left keeps 1-10: " .. held("Virtual-1"), held("Virtual-1") == "1:2")
check("the twin's rule is left out for another monitor on its port", M.port_rule("Virtual-2", QEMU) == false)
check("and kept for the twin on its own", M.port_rule("Virtual-1", QEMU) == true)
local executed = {}
hl.exec_cmd = function(command) executed[#executed + 1] = command end
check("the twin back on its port is checked", M.check_port_rule({ name = "Virtual-2", description = QEMU }) == true)
check("and the config loaded again for it: " .. table.concat(executed, ","), executed[1] == "hyprctl reload")
executed = {}
monitors[2].description = QEMU
M = load(QEMU .. " (Virtual-2)", "config.reloaded", "Virtual-2")
M.port_rule("Virtual-2", QEMU)
check("the twin on its own port is the main display: " .. held("Virtual-2"), held("Virtual-2") == "1:3")
check("the twin plugged in again on its port reloads nothing", M.check_port_rule(monitors[2]) == false and #executed == 0)
check("another monitor plugged in on the port reloads", M.check_port_rule({ name = "Virtual-2", description = DELL }) == true)
monitors = {}
M = load(nil, "config.reloaded")
check("with nothing on the port, as the session starts, the rule applies", M.port_rule("Virtual-2", QEMU) == true)

-- ---- the shell learns a renumbered workspace: Quickshell reads every
-- workspace again only when the config loads, so a renumber outside a load
-- loads it once more (round 2: a "3" left on display 2's bar)

write("monitor-workspaces", "0\tVirtual-1\t" .. QEMU .. "\n1\tVirtual-2\t" .. QEMU .. " #2\n")
write("monitor-workspaces-merged", "")
setup({ { 1, "DP-1", 1 }, { 2, "DP-1", 2, true }, { 11, "DP-3", 1, true } })
monitors[1].name, monitors[1].description = "Virtual-1", QEMU
monitors[2].name, monitors[2].description = "Virtual-2", QEMU
local second = monitors[2]
executed = {}
M = load(nil, "config.reloaded")
check("a config load reloads nothing: " .. table.concat(executed, ","), #executed == 0)
-- Unplugged: Hyprland moves its workspace to the monitor left.
monitors = { monitors[1] }
workspace_of(11).monitor = monitors[1]
focused = monitors[1]
for _, fn in ipairs(handlers["monitor.removed"]) do
  fn(second)
end
check("display 2's workspace joins display 1's block: " .. held("Virtual-1"), held("Virtual-1") == "1:1 2:2 3:1")
check("and the config loads once more for the shell: " .. table.concat(executed, ","), #executed == 1 and executed[1] == "hyprctl reload")
-- Plugged in again: Hyprland shows the next free number on it. The timers
-- wait here, to see that the load comes once, after the renumbering.
timers = {}
executed = {}
monitors[2] = second
workspaces[#workspaces + 1] = { id = 4, name = "4", special = false, monitor = second, windows = 0 }
second.active_workspace = workspaces[#workspaces]
for _, fn in ipairs(handlers["monitor.added"]) do
  fn(second)
end
check("display 2 has its own workspace back: " .. held("Virtual-2"), held("Virtual-2"):find("11:1", 1, true) ~= nil)
check("and shows it: " .. tostring(second.active_workspace and second.active_workspace.id), second.active_workspace and second.active_workspace.id == 11)
check("the config waits to load: " .. table.concat(executed, ","), #executed == 0)
local waiting = timers
timers = nil
for _, fn in ipairs(waiting) do
  fn()
end
check("then loads once more for the shell, once: " .. table.concat(executed, ","), #executed == 1 and executed[1] == "hyprctl reload")

os.execute("rm -rf " .. state)
if failed > 0 then
  os.exit(1)
end
print("monitor-workspaces: ok")
