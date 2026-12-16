-- Which window is in front, where Alt+Tab goes (D-159), the halves of a
-- floating workspace (D-165) and which rules karchy's own windows get
-- (D-175): karchy's real default/hypr/stacking.lua, window-switch.lua,
-- snap.lua, workspace-modes.lua and the window rules of apps/system.lua and
-- apps/vms.lua under a stand-in for Hyprland's `hl` that keeps the windows'
-- stacking order, focus history, place and size the way Hyprland does.
--
--   lua tests/window-stacking.lua        (from the checkout)

-- The checkout this file is in, not $KARCHY_PATH (on a karchy machine that is
-- the installed copy).
local repo = (arg and arg[0] or ""):match("^(.*)/tests/[^/]*$") or "."
package.path = repo .. "/?.lua;" .. package.path

-- No Hyprland session: what the files read of the running one (the titlebar
-- plugin's build for it) is the stand-in's, whichever machine runs this.
local getenv = os.getenv
os.getenv = function(name)
  if name == "HYPRLAND_INSTANCE_SIGNATURE" then return nil end
  return getenv(name)
end

-- ---- the stand-in

local stack = {} -- windows in stacking order, the one in front last
local history = {} -- addresses, the one with the keyboard first
local handlers = {} -- event name -> functions
local rules = {} -- every hl.window_rule call
local workspace = { id = 1 }
local executed = {} -- every hl.exec_cmd
local said = {} -- every custom event: what the shell's switcher is told
local focused_workspaces = {} -- every workspace focused by a dispatch
local floated = {} -- every float dispatch: "<address> on" or "<address> off"
local alt_down = true -- whether the key that ends an Alt+Tab walk is held
local swap_answer = { ok = true } -- what Hyprland's swap answers
local swaps = 0 -- how many times it was asked
local pointer = { x = 0, y = 0 }
-- Two monitors side by side, the bar's 31 pixels reserved on each.
local monitors = {
  { name = "LEFT", x = 0, y = 0, width = 1280, height = 800, scale = 1, transform = 0, reserved = { top = 31 } },
  { name = "RIGHT", x = 1280, y = 0, width = 1920, height = 1080, scale = 1, transform = 0, reserved = { top = 31 } },
}
local monitor_workspace = { LEFT = workspace, RIGHT = { id = 11 } }
local second_monitor = false
local config = {
  ["general.gaps_out"] = { left = 10, right = 10, top = 10, bottom = 10 },
  ["general.gaps_in"] = { left = 5, right = 5, top = 5, bottom = 5 },
  ["general.border_size"] = 2,
  ["plugin.hyprbars.enabled"] = true,
  ["plugin.hyprbars.bar_height"] = 30,
}

-- Half away from zero, as hyprutils rounds a box.
local function rounded(value)
  return value < 0 and -math.floor(-value + 0.5) or math.floor(value + 0.5)
end

-- A place as the Lua config is told it: cut to a whole pixel.
local function whole(value)
  return value < 0 and math.ceil(value) or math.floor(value)
end

local function fire(name, ...)
  for _, handler in ipairs(handlers[name] or {}) do
    handler(...)
  end
end

local function find(address)
  for index, window in ipairs(stack) do
    if window.address == address then
      return window, index
    end
  end
end

local function focus(window, reason)
  for index, address in ipairs(history) do
    if address == window.address then
      table.remove(history, index)
      break
    end
  end
  table.insert(history, 1, window.address)
  fire("window.active", window, reason)
end

local window_meta = {
  __index = function(window, key)
    if key == "active" then
      return history[1] == window.address
    elseif key == "focus_history_id" then
      for index, address in ipairs(history) do
        if address == window.address then
          return index - 1
        end
      end
      return 99
    end
  end,
}

local function open(address, fields)
  local window = setmetatable({ address = address, mapped = true, workspace = workspace, pid = 1, tags = {}, fullscreen = 0, floating = false }, window_meta)
  for key, value in pairs(fields or {}) do
    window[key] = value
  end
  table.insert(stack, window)
  fire("window.open_early", window)
  focus(window, 65536)
  fire("window.open", window)
  return window
end

local function selected(selector)
  if type(selector) == "table" then
    return selector
  end
  return (find((tostring(selector):gsub("^address:", ""))))
end

local actions = {
  zorder = function(args)
    local window, index = find(selected(args.window).address)
    table.remove(stack, index)
    if args.mode == "top" then
      table.insert(stack, window)
      window.allowed_over_fullscreen = true
    else
      table.insert(stack, 1, window)
      window.allowed_over_fullscreen = false
    end
  end,
  tag = function(args)
    local window = selected(args.window)
    if args.tag:sub(1, 1) == "+" then
      table.insert(window.tags, args.tag:sub(2))
    else
      for index, name in ipairs(window.tags) do
        if name == args.tag:sub(2) then
          table.remove(window.tags, index)
          break
        end
      end
    end
  end,
  focus = function(args)
    local window = args.window and selected(args.window)
    if window then
      focus(window, 4)
      -- Hyprland puts the pointer in the middle of a window it is told to focus.
      if window.middle then pointer = window.middle end
    end
    if args.workspace then
      table.insert(focused_workspaces, args.workspace)
    end
  end,
  pointer = function(args) pointer = args end,
  event = function(text)
    table.insert(said, text)
  end,
  swap = function()
    swaps = swaps + 1
    return swap_answer
  end,
  -- Recorded, not applied: the windows here say themselves whether they float.
  float = function(args)
    local window, index = find(selected(args.window).address)
    table.insert(floated, window.address .. " " .. args.action)
    -- Hyprland puts a window it floats in front.
    if args.action == "on" then
      table.insert(stack, table.remove(stack, index))
    end
  end,
  fullscreen = function(args)
    local window = args.window and selected(args.window) or (find(history[1]))
    if window then
      window.fullscreen = args.action == "unset" and 0 or (args.mode == "maximized" and 1 or 2)
    end
  end,
  -- Hyprland resizes a floating window around its middle, and the app is
  -- given the size its box has with each edge rounded half away from zero
  -- (hyprutils' CBox::round).
  resize = function(args)
    local window = selected(args.window)
    local x = window.at.x + (window.size.x - args.x) / 2
    local y = window.at.y + (window.size.y - args.y) / 2
    window.at = { x = x, y = y }
    window.size = { x = rounded(x + args.x) - rounded(x), y = rounded(y + args.y) - rounded(y) }
  end,
  move = function(args)
    local window = selected(args.window)
    if args.monitor then
      for _, monitor in ipairs(monitors) do
        if monitor.name == args.monitor then
          -- A floating window keeps its place from the monitor's corner.
          if window.floating and window.at and window.monitor then
            window.at = { x = window.at.x - window.monitor.x + monitor.x, y = window.at.y - window.monitor.y + monitor.y }
          end
          window.monitor, window.workspace = monitor, monitor_workspace[monitor.name]
        end
      end
    elseif args.relative == false then
      window.at = { x = args.x, y = args.y }
    end
  end,
}

local function action(kind)
  return function(args) return { kind = kind, args = args or {} } end
end

-- A window list as Hyprland filters it: by workspace, by tag.
local function windows_where(keep)
  local found = {}
  for _, window in ipairs(stack) do
    if keep(window) then
      table.insert(found, window)
    end
  end
  return found
end

hl = setmetatable({
  dsp = setmetatable({
    focus = action("focus"),
    event = action("event"),
    cursor = { move = action("pointer") },
    window = setmetatable({
      alter_zorder = action("zorder"),
      float = action("float"),
      tag = action("tag"),
      bring_to_top = action("none"),
      fullscreen = action("fullscreen"),
      resize = action("resize"),
      move = action("move"),
      swap = action("swap"),
    }, {
      __index = function() return action("none") end,
    }),
  }, { __index = function() return action("none") end }),
  -- A dispatcher, or a Lua function (`hyprctl dispatch 'o.focus_window(...)'`).
  dispatch = function(dispatcher)
    if type(dispatcher) == "function" then
      dispatcher()
    elseif actions[dispatcher.kind] then
      return actions[dispatcher.kind](dispatcher.args)
    end
  end,
  on = function(name, handler)
    handlers[name] = handlers[name] or {}
    table.insert(handlers[name], handler)
    return {
      remove = function()
        for index, registered in ipairs(handlers[name]) do
          if registered == handler then
            table.remove(handlers[name], index)
            return
          end
        end
      end,
    }
  end,
  timer = function(fn) fn() end,
  window_rule = function(rule) table.insert(rules, rule) end,
  get_window = selected,
  get_windows = function(filter)
    return windows_where(function(window)
      if not (filter and filter.tag) then
        return true
      end
      for _, name in ipairs(window.tags) do
        if name == filter.tag or name == filter.tag .. "*" then
          return true
        end
      end
      return false
    end)
  end,
  get_workspace_windows = function(selector)
    local id = type(selector) == "table" and selector.id or tonumber(selector)
    return windows_where(function(window) return window.workspace.id == id end)
  end,
  -- Alt, by its keycode.
  is_key_down = function(keycode) return alt_down and keycode == 64 end,
  get_cursor_pos = function() return { x = pointer.x, y = pointer.y } end,
  get_active_window = function() return (find(history[1])) end,
  get_active_workspace = function() return workspace end,
  get_monitors = function() return monitors end,
  get_config = function(key) return config[key] end,
  -- The monitor in a direction: the second is right of the first.
  get_monitor = function(direction)
    for _, monitor in ipairs(monitors) do
      if monitor.name == direction then
        return monitor
      end
    end
    if not second_monitor then
      return nil
    end
    return (direction == "r" and monitors[2]) or (direction == "l" and monitors[1]) or nil
  end,
  exec_cmd = function(command) table.insert(executed, command) end,
  plugin = { hyprbars = {}, load = function() end },
}, { __index = function() return function() end end })

-- ---- checks

local checks = 0
local function eq(got, want, what)
  checks = checks + 1
  if got ~= want then
    error(string.format("%s: got %s, want %s", what, tostring(got), tostring(want)), 2)
  end
end

local function order()
  local addresses = {}
  for _, window in ipairs(stack) do
    table.insert(addresses, window.address)
  end
  return table.concat(addresses, " ")
end

local function tagged(window, tag)
  for _, name in ipairs(window.tags) do
    if name == tag then
      return true
    end
  end
  return false
end

local function reset()
  stack, history = {}, {}
end

require("default.hypr.helpers")
require("default.hypr.window-switch")
require("default.hypr.snap")
local workspace_modes = require("default.hypr.workspace-modes")
o.OVER_GAME_TAG = "karchy-over-game"
require("default.hypr.stacking")
require("default.hypr.apps.system")
require("default.hypr.apps.vms")

-- Files as another app's dialog (D-207): matched by the title it opens
-- with, floating and in front like the portal's own dialog.
local picker_tags = {}
for _, rule in ipairs(rules) do
  if rule.match and rule.match.initial_title == "^Files picker .*$" then
    eq(rule.match.class, "^karchy-shell$", "a picker is a shell window")
    picker_tags[#picker_tags + 1] = rule.tag
  end
end
table.sort(picker_tags)
eq(table.concat(picker_tags, " "), "+floating-window +stay-in-front", "a picker floats and stays in front of its app")
-- An app's question in the shell's card (D-245): floats at its own size,
-- centred, in front; not the floating-window tag, whose size is a window's.
local prompt_rules = {}
for _, rule in ipairs(rules) do
  if rule.match and rule.match.initial_title == "^karchy prompt .*$" then
    eq(rule.match.class, "^karchy-shell$", "a prompt is a shell window")
    if rule.tag then prompt_rules[#prompt_rules + 1] = "tag" .. rule.tag end
    if rule.float then prompt_rules[#prompt_rules + 1] = "float" end
    if rule.center then prompt_rules[#prompt_rules + 1] = "center" end
    eq(rule.size, nil, "a prompt keeps its own size")
  end
end
table.sort(prompt_rules)
eq(table.concat(prompt_rules, " "), "center float tag+karchy-float-rule tag+stay-in-front", "a prompt floats, centred, in front of its app")
for _, entry in ipairs(o.floating_apps.tagged["stay-in-front"] or {}) do
  eq(entry.pattern ~= "^karchy-shell$", true, "the picker rule doesn't put every shell window in front")
end
local static_rules = rules

local ALT, RELEASED = 64, 0
local next_window, previous_window = o.switch_window(1), o.switch_window(-1)
local cancel = o.cancel_window_switch()
local function let_go()
  fire("input.keyboard.key", ALT, 0, RELEASED)
end

-- Alt+Tab swaps the two windows used last, however many are open, and
-- nothing changes before Alt is let go.
local a, b, c, d = open("a"), open("b"), open("c"), open("d")
next_window()
eq(history[1], "d", "pressing Tab alone changes no focus")
eq(said[#said], "karchy-window-switch show 2 d c b a", "the switcher is told the windows, last used first, and the target")
let_go()
eq(history[1] .. history[2], "cd", "letting go goes to the window used before this one")
eq(said[#said], "karchy-window-switch hide", "and the switcher is told the walk is over")
next_window()
let_go()
eq(history[1], "d", "and back with one more press")

-- With Alt held each press goes one further back, Shift+Tab forward again.
next_window()
next_window()
next_window()
eq(said[#said], "karchy-window-switch show 4 d c b a", "three presses with Alt held go three windows back")
previous_window()
eq(said[#said], "karchy-window-switch show 3 d c b a", "Shift+Tab goes one forward again")
eq(#handlers["input.keyboard.key"], 1, "the key release is watched during a walk")
let_go()
eq(history[1] .. history[2], "bd", "after the walk the window it left is second, and the ones passed were never focused")
eq(#handlers["input.keyboard.key"], 0, "and no key is watched once the walk is over")

-- Alt+Escape gives the walk up: nothing moves.
next_window()
next_window()
cancel()
eq(said[#said], "karchy-window-switch hide", "Alt+Escape closes the switcher")
let_go()
eq(history[1] .. history[2], "bd", "and the window stays the one it was")

-- A walk broken off by a click ends where things are; focus that only
-- followed the pointer does not break it.
next_window()
focus(a, 48)
eq(said[#said], "karchy-window-switch hide", "a click ends the walk")
let_go()
eq(history[1], "a", "and letting go changes nothing after it")
next_window()
focus(c, 1)
let_go()
eq(history[1], "b", "focus that followed the pointer leaves the walk going where it went")

-- A window that closes during the walk leaves it.
next_window()
next_window()
eq(said[#said], "karchy-window-switch show 3 b c a d", "two presses: the third window")
table.remove(stack, select(2, find("a")))
fire("window.close", a)
eq(said[#said], "karchy-window-switch show 3 b c d", "a window that closed is gone from the switcher, the target the next one")
let_go()
eq(history[1], "d", "and letting go goes to what the switcher showed")
for index, address in ipairs(history) do
  if address == "a" then
    table.remove(history, index)
  end
end

-- Without a key to let go (the action run from a command) a press is a whole switch.
alt_down = false
next_window()
eq(history[1], "b", "with no modifier held one press switches at once")
eq(#handlers["input.keyboard.key"], 0, "and leaves no walk behind")
alt_down = true

-- Minimized windows come after the open ones, however recently they were
-- used, and stopping on one brings it back (D-165).
local minimized = open("min", { workspace = { id = -98, name = "special:minimized" }, tags = { "karchy-minimized-from-1" } })
local elsewhere = open("far", { workspace = { id = -98, name = "special:minimized" }, tags = { "karchy-minimized-from-7" } })
focus(b, 4)
next_window()
eq(said[#said], "karchy-window-switch show 2 b d c min*", "a window minimized from this workspace is last, marked; one from another is not there")
previous_window()
previous_window()
eq(said[#said], "karchy-window-switch show 4 b d c min*", "Shift+Tab from the first window goes round to it")
executed = {}
let_go()
eq(executed[1], "karchy-hyprland-window-restore min", "stopping on a minimized window restores it")
eq(history[1], "b", "which is the restore command's to focus")
table.remove(stack, select(2, find("min")))
table.remove(stack, select(2, find("far")))
executed = {}

-- Alt+Tab walks the workspace each monitor shows, as Windows' Alt+Tab has
-- every monitor's windows: the other monitor's open windows by when they were
-- used, the ones minimized from its workspace after the open ones, and none
-- from a workspace no monitor shows.
reset()
local right_workspace = { id = 11 }
monitors[1].active_workspace, monitors[2].active_workspace = workspace, right_workspace
local l1 = open("l1")
local r1 = open("r1", { workspace = right_workspace, monitor = monitors[2] })
local l2 = open("l2")
open("hid", { workspace = { id = 2 } })
open("rmin", { workspace = { id = -98, name = "special:minimized" }, tags = { "karchy-minimized-from-11" } })
focus(l2, 4)
next_window()
eq(said[#said], "karchy-window-switch show 2 l2 r1 l1 rmin*", "the other monitor's window in the order of use; a hidden workspace's not at all")
let_go()
eq(history[1], "r1", "letting go on a window of the other monitor focuses it there")
focus(l1, 4)
focused_workspaces, executed = {}, {}
next_window()
previous_window()
previous_window()
eq(said[#said], "karchy-window-switch show 4 l1 r1 l2 rmin*", "Shift+Tab round to the window minimized from the other monitor's workspace")
let_go()
eq(focused_workspaces[1], "11", "stopping on it puts the workspace it was minimized from in front first")
eq(executed[1], "karchy-hyprland-window-restore rmin", "and brings it back there")
monitors[1].active_workspace, monitors[2].active_workspace = nil, nil
focused_workspaces, executed = {}, {}

-- A floating window that gets the keyboard is raised, unless the pointer gave it.
reset()
local one, two = open("one", { floating = true, tags = { o.FLOAT_RULE_TAG .. "*" } }), open("two", { floating = true, tags = { o.FLOAT_RULE_TAG .. "*" } })
eq(tagged(one, "karchy-dialog"), false, "a window a float rule floated is not a dialog")
focus(one, 4)
eq(order(), "two one", "focused by command, a floating window comes to the front")
focus(two, 1)
eq(order(), "two one", "focus that followed the pointer raises nothing")
local tile = open("tile")
focus(tile, 256)
eq(order(), "two one tile", "a tiled window is not restacked")

-- A dialog is what floats as it opens without a float rule; it stays in front of its app.
reset()
local app = open("app", { floating = true, pid = 7, tags = { workspace_modes.OPENED_TAG .. "*" } })
local other = open("other", { floating = true, pid = 8, tags = { workspace_modes.OPENED_TAG .. "*" } })
local dialog = open("dialog", { floating = true, pid = 7 })
eq(tagged(dialog, "karchy-dialog"), true, "a window Hyprland floated itself is a dialog")
focus(other, 48)
eq(order(), "app dialog other", "another app's window goes in front of the dialog")
focus(app, 48)
eq(order(), "other app dialog", "a click on its own app leaves the dialog in front")
local chooser = open("chooser", { floating = true, pid = 9, tags = { o.FLOAT_RULE_TAG .. "*", "stay-in-front*" } })
focus(other, 48)
eq(order(), "app dialog other chooser", "a stay-in-front window stays in front of every app window")
focus(dialog, 48)
eq(order(), "app other chooser dialog", "a dialog that is clicked comes to the front itself")

-- A floating workspace floats only what would tile, and puts a focused maximized window in front.
reset()
rules = {}
o.workspace_mode({ default = "floating" })
local open_rule
for _, rule in ipairs(rules) do
  if rule.name == "karchy-floating-open-1" then
    open_rule = rule
  end
end
eq(open_rule ~= nil and open_rule.match.float, false, "the rule that floats what opens there leaves dialogs alone")

local big = open("big", { floating = true, pid = 7, fullscreen = 1, tags = { workspace_modes.OPENED_TAG .. "*" } })
local small = open("small", { floating = true, pid = 8, tags = { workspace_modes.OPENED_TAG .. "*" } })
eq(big.fullscreen, 1, "a maximized window stays maximized when another app window opens (D-165)")
local prompt = open("prompt", { floating = true, pid = 7 })
focus(small, 256)
eq(small.allowed_over_fullscreen, true, "a window given the keyboard comes in front of the maximized one")
focus(big, 48)
eq(small.allowed_over_fullscreen, false, "the maximized window, clicked, has the others behind it")
eq(prompt.allowed_over_fullscreen, true, "and keeps its own dialog in front")

-- karchy's own windows are app windows with a size of their own (D-175). No
-- float rule names them, so on a tiling workspace they tile like any app.
local own_titles = { "^Settings$", "^Quick install$", "^Updates$", "^Virtual machines$", "^Containers$", "^Agent screens$", "^Task manager$" }
eq(#o.own_size_apps, #own_titles, "karchy's own windows are app windows with a size of their own")
for index, title in ipairs(own_titles) do
  local named = 0
  for _, rule in ipairs(static_rules) do
    if rule.match and rule.match.title == title then
      named = named + 1
    end
  end
  eq(named, 0, "no rule floats or places " .. title .. " on a tiling workspace")
  eq(o.own_size_apps[index].class, "^karchy-shell$", title .. " is matched as a shell window")
end

-- On a floating workspace a rule of their own floats them in the middle at
-- the size they give themselves, and the rule that sizes app windows there
-- leaves them out.
local function rule_named(name)
  local found
  for _, rule in ipairs(rules) do
    if rule.name == name then
      found = rule
    end
  end
  return found
end
local own_rule = rule_named("karchy-floating-own-size-1")
eq(own_rule ~= nil and own_rule.enabled and own_rule.match.title, "^Settings$", "a floating workspace has a rule for Settings")
eq(own_rule.match.class, "^karchy-shell$", "of the shell's class: another app's window named Settings is not it")
eq(own_rule.match.workspace, "r[1-2147483647]", "on every floating workspace")
eq(tostring(own_rule.float) .. " " .. tostring(own_rule.center), "true true", "floating, in the middle")
eq(own_rule.size, "min(900,monitor_w*0.85) min(680,monitor_h*0.85)", "at the size Settings gives itself, 85% of a smaller screen")
eq(rule_named("karchy-floating-own-size-3").size, "min(760,monitor_w*0.85) min(640,monitor_h*0.85)", "each at its own")
eq(own_rule.tag, "+" .. workspace_modes.OPENED_TAG, "claimed by the mode like any app window")
eq(rule_named("karchy-floating-own-size-7").match.title, "^Task manager$", "and one for each of the seven")
eq(rule_named("karchy-floating-own-size-8"), nil, "and no more")
eq(open_rule.match.class:find("(?:^karchy-shell$)", 1, true) ~= nil, true, "the rule that sizes app windows leaves karchy's own out, by the shell's class")
local _, shell_classes = open_rule.match.class:gsub("karchy%-shell", "")
eq(shell_classes, 1, "named once for all of them")
eq(open_rule.match.title == nil or open_rule.match.title:find("Settings", 1, true) == nil, true, "and not by a title another app's window can have")

-- Claimed, it tiles when it is carried to a workspace that tiles.
reset()
floated = {}
local settings = open("settings", { floating = true, pid = 5, tags = { workspace_modes.OPENED_TAG .. "*" } })
eq(tagged(settings, workspace_modes.FLOATED_TAG), true, "the mode claims a window of karchy's own it floated")
eq(tagged(settings, "karchy-dialog"), false, "and it is no dialog")
o.workspace_mode({ workspace = 3, mode = "dwindle" })
eq(rule_named("karchy-floating-own-size-10").match.workspace, "r[4-2147483647]", "a workspace that tiles is left out of its rules")
fire("window.move_to_workspace", settings, { id = 3 })
eq(floated[#floated], "settings off", "carried to a tiling workspace, it tiles")
eq(tagged(settings, workspace_modes.FLOATED_TAG), false, "and is the mode's no longer")
o.workspace_mode({ workspace = 3, mode = "floating" })

-- Halves (D-165). Still on the floating workspace: Super+Left and Super+Right
-- put a window on a half, the tile two windows would share on a tiling one.
reset()
local function box(window)
  return string.format("%d,%d %dx%d", whole(window.at.x), whole(window.at.y), window.size.x, window.size.y)
end
local function app(address, fields)
  local window = { floating = true, monitor = monitors[1], at = { x = 200, y = 100 }, size = { x = 800, y = 500 }, tags = { workspace_modes.OPENED_TAG .. "*" } }
  for key, value in pairs(fields or {}) do
    window[key] = value
  end
  return open(address, window)
end
local snap_left, snap_right = o.snap_window("l"), o.snap_window("r")
local focus_left = o.on_tiling_workspace({ kind = "focus-left" }, "focus left")
local moved = 0
actions["focus-left"] = function() moved = moved + 1 end

local win = app("win")
focus_left()
eq(moved, 0, "on a floating workspace Super+Left does not move the focus")
snap_left()
eq(box(win), "12,73 621x715", "Super+Left puts the window on the left half, under its titlebar")
snap_left()
eq(box(win), "12,73 621x715", "and leaves it there with no monitor on that side")
snap_right()
eq(box(win), "200,100 800x500", "Super+Right brings it back to the place and size it had")
eq(table.concat(win.tags, " "):find("before-snap", 1, true), nil, "and nothing is remembered any more")
snap_right()
eq(box(win), "647,73 621x715", "one more press puts it on the right half")

-- Super+Up maximizes it, Super+Down brings it back to its half, then puts
-- it on the bottom quarter, then minimizes it (D-277).
hl.dispatch(hl.dsp.window.fullscreen({ mode = "maximized", action = "set" }))
o.window_down()
eq(win.fullscreen .. " " .. box(win), "0 647,73 621x715", "Super+Down on the maximized window: back on its half")
o.window_down()
eq(box(win), "647,452 621x336", "Super+Down on a half: its bottom quarter")
eq(#executed, 0, "nothing was minimized on the way")
o.window_down()
eq(executed[1], "karchy-hyprland-window-minimize win", "Super+Down on a bottom quarter minimizes the window")
executed = {}

-- Quarters, as on Windows: Super+Up from the bottom quarter is the half
-- again, then the top quarter, then maximized; Super+Down walks back.
o.window_up()
eq(box(win), "647,73 621x715", "Super+Up on a bottom quarter: the half again")
o.window_up()
eq(box(win), "647,73 621x335", "Super+Up on a half: its top quarter")
o.window_up()
eq(win.fullscreen, 1, "Super+Up on a top quarter maximizes the window")
o.window_down()
eq(win.fullscreen .. " " .. box(win), "0 647,73 621x335", "and Super+Down brings it back to the quarter")
snap_left()
eq(box(win), "12,73 621x335", "Super+Left on the top-right quarter: the top-left one")
snap_left()
eq(box(win), "12,73 621x335", "and once more, with no monitor on that side: it stays")
o.window_down()
eq(box(win), "12,73 621x715", "Super+Down on the top quarter: the half")
o.window_down()
snap_right()
eq(box(win), "647,452 621x336", "Super+Right on the bottom-left quarter: the bottom-right one")
o.window_up()
snap_left()
eq(box(win), "200,100 800x500", "from the half, the arrow the other way still gives the place and size it had")
eq(#executed, 0, "and nothing was minimized")
o.window_up()
eq(win.fullscreen, 1, "Super+Up on a window on no half maximizes it")
o.window_down()
eq(win.fullscreen .. " " .. box(win), "0 200,100 800x500", "and Super+Down brings it back")

-- A maximized window goes straight to the half the arrow points at, also one
-- maximized from the other half, and comes back to the size it had before
-- either.
win.fullscreen = 1
snap_left()
eq(win.fullscreen .. " " .. box(win), "0 12,73 621x715", "a maximized window snaps")
win.fullscreen = 1
snap_right()
eq(win.fullscreen .. " " .. box(win), "0 647,73 621x715", "maximized from the left half, Super+Right goes to the right half")
snap_left()
eq(box(win), "200,100 800x500", "and it comes back to its own size from there")

-- A fractional scale reaches Lua as a 32-bit float (1.6 as 1.6000000238...),
-- so 2560 / 1.6 comes out just under 1600. The area is Hyprland's own
-- rounded size, or every half and every fit would stop a pixel short of the
-- right and bottom edges.
local scaled = workspace_modes.work_area({ x = 0, y = 0, width = 2560, height = 1600, scale = 1.6000000238418579, transform = 0, reserved = { top = 31 } })
eq(scaled.w .. "x" .. scaled.h, "1600x969", "at 1.6x a 2560x1600 monitor is 1600x1000, less the bar")
scaled = workspace_modes.work_area({ x = 0, y = 0, width = 1920, height = 1080, scale = 1.3333333730697632, transform = 1, reserved = {} })
eq(scaled.w .. "x" .. scaled.h, "810x1440", "and a turned 1920x1080 one at 1.33x is 810x1440")

-- Dragged off its half the window keeps the half's size, and Super+Down gives
-- the earlier size back where the window now is.
snap_left()
win.at = { x = 300, y = 200 }
o.window_down()
eq(box(win), "300,200 800x500", "a window dragged off its half gets its size back where it is")
win.at = { x = 200, y = 100 }
snap_left()
win.at = { x = 300, y = 200 }
snap_right()
snap_left()
eq(box(win), "200,100 800x500", "snapped again after a drag, it still comes back to what it had before the first snap")

-- A window given a size by hand is its own size: nothing to give back.
snap_left()
win.at, win.size = { x = 300, y = 200 }, { x = 700, y = 400 }
executed = {}
o.window_down()
eq(box(win) .. " " .. #executed, "300,200 700x400 1", "a window resized by hand since is minimized, not resized")

-- The bar docks while a window is maximized, which moves the top of the
-- area by its margin. A window snapped then is still on its half, and takes
-- the half as it is once the bar floats again.
win.at, win.size = { x = 200, y = 100 }, { x = 800, y = 500 }
monitors[1].reserved.top = 26
snap_left()
eq(box(win), "12,68 621x720", "snapped under the docked bar")
monitors[1].reserved.top = 31
fire("window.fullscreen", win)
eq(box(win), "12,73 621x715", "the half follows the bar when it floats again")
snap_right()
eq(box(win), "200,100 800x500", "and the window on it still comes back to what it had")
monitors[1].reserved.top = 26
snap_left()
monitors[1].reserved.top = 31
snap_right()
eq(box(win), "200,100 800x500", "a half the bar has moved away from is still the half the window is on")

-- A window that draws its own title bar (D-210) has none of karchy's above
-- it: its half starts where a titlebar would, and is that much taller.
win.at, win.size = { x = 200, y = 100 }, { x = 800, y = 500 }
eq(workspace_modes.titlebar_height(win), 30, "karchy's titlebar takes room above a window that has it")
table.insert(win.tags, "karchy-own-titlebar")
eq(workspace_modes.titlebar_height(win), 0, "and none above a window with its own")
snap_left()
eq(box(win), "12,43 621x745", "a window with its own title bar fills the half, with no room left for karchy's")
snap_right()
eq(box(win), "200,100 800x500", "and comes back from it")
table.remove(win.tags)

-- With a monitor on that side the window goes on to it, onto the half it
-- enters by, and what it comes back to moves with it.
second_monitor = true
monitor_workspace.RIGHT = workspace
win.at, win.size = { x = 200, y = 100 }, { x = 800, y = 500 }
snap_right()
snap_right()
eq(win.monitor.name .. " " .. box(win), "RIGHT 1292,73 941x995", "from the right half: the left half of the monitor on the right")
snap_right()
eq(box(win), "1480,100 800x500", "and Super+Right there: the place it had, on the monitor it is on")
win.monitor, win.at = monitors[1], { x = 200, y = 100 }
snap_right()
o.window_up()
snap_right()
eq(win.monitor.name .. " " .. box(win), "RIGHT 1292,73 941x475", "from the top-right quarter: the top-left quarter of the monitor on the right")
snap_right()
eq(box(win), "2247,73 941x475", "and Super+Right there: the top-right quarter beside it")
o.window_down()
snap_left()
eq(box(win), "1480,100 800x500", "its place from before moved with it")
second_monitor = false
win.monitor = monitors[1]

-- A quarter follows the bar too: the middle of the screen moves with it.
win.at, win.size = { x = 200, y = 100 }, { x = 800, y = 500 }
monitors[1].reserved.top = 26
snap_left()
o.window_down()
eq(box(win), "12,450 621x338", "a bottom quarter under the docked bar")
monitors[1].reserved.top = 31
fire("window.fullscreen", win)
eq(box(win), "12,452 621x336", "the quarter follows the bar when it floats again")
o.window_up()
snap_right()
eq(box(win), "200,100 800x500", "and the window still comes back to what it had")

-- A dialog keeps the size its app gave it, and a tiling workspace keeps the
-- keys for the focus.
local ask = open("ask", { floating = true, monitor = monitors[1], at = { x = 400, y = 300 }, size = { x = 300, y = 200 } })
snap_left()
eq(box(ask), "400,300 300x200", "a dialog is not snapped")

o.workspace_mode({ workspace = "2", mode = "dwindle" })
workspace = { id = 2 }
local float = open("float", { floating = true, monitor = monitors[1], at = { x = 100, y = 100 }, size = { x = 400, y = 300 }, tags = { o.FLOAT_RULE_TAG .. "*" } })
snap_left()
focus_left()
eq(box(float) .. " " .. moved, "100,100 400x300 1", "on a tiling workspace Super+Left moves the focus and snaps nothing")
-- Super+Up and Super+Down maximize and restore or minimize on a tiling
-- workspace too (D-310, which reverses D-276).
executed = {}
o.window_up()
eq(float.fullscreen, 1, "on a tiling workspace Super+Up maximizes the window")
o.window_down()
eq(float.fullscreen .. " " .. #executed, "0 0", "and Super+Down brings it back")
o.window_down()
eq(executed[1], "karchy-hyprland-window-minimize float", "and then minimizes it")
local tiled = open("tiled", { floating = false, monitor = monitors[1], at = { x = 10, y = 41 }, size = { x = 1260, y = 749 } })
o.window_up()
eq(tiled.fullscreen .. " " .. box(tiled), "1 10,41 1260x749", "a tile is maximized, not made a quarter")
o.window_down()
eq(tiled.fullscreen, 0, "and comes back as a tile")
table.remove(stack, select(2, find("tiled")))
table.remove(history, 1)
focus(float, 4)
executed = {}

-- Super+Shift and an arrow swap; on a tiling workspace with no window that
-- way the window goes on to the monitor that way (D-278).
local tile = open("tile", { floating = false, monitor = monitors[1] })
second_monitor = true
o.swap_window("r")()
eq(tile.monitor.name, "LEFT", "a window that was swapped stays on its monitor")
swap_answer = { ok = false, code = "not_found", level = "info" }
o.swap_window("l")()
eq(tile.monitor.name, "LEFT", "with no monitor that way, nothing moves")
o.swap_window("r")()
eq(tile.monitor.name, "RIGHT", "with nothing to swap with, a tile goes on to the monitor that way")
tile.monitor = monitors[1]
swap_answer = { ok = false, code = "invalid_state", level = "warning" }
o.swap_window("r")()
eq(tile.monitor.name, "LEFT", "a fullscreen window, which can't swap, doesn't move either")
swap_answer = { ok = false, code = "not_found", level = "info" }
workspace = { id = 1 }
local loose = app("loose")
swaps = 0
o.swap_window("r")()
eq(loose.monitor.name .. " " .. swaps, "LEFT 0", "on a floating workspace the swap action does nothing")

-- On a floating workspace Super+Shift and an arrow move the window to the
-- monitor that way, where it is the same (D-311).
local to_left, to_right = o.move_to_monitor("l"), o.move_to_monitor("r")
monitor_workspace.RIGHT = workspace
to_left()
eq(loose.monitor.name .. " " .. box(loose), "LEFT 200,100 800x500", "with no monitor that way, it stays")
to_right()
eq(loose.monitor.name .. " " .. box(loose), "RIGHT 1480,100 800x500", "a free window keeps its place from the monitor's corner")
to_left()
eq(loose.monitor.name .. " " .. box(loose), "LEFT 200,100 800x500", "and back")
snap_left()
to_right()
eq(loose.monitor.name .. " " .. box(loose), "RIGHT 1292,73 941x995", "a left half is the left half of the next monitor")
o.window_up()
snap_right()
to_left()
eq(loose.monitor.name .. " " .. box(loose), "LEFT 647,73 621x335", "a top-right quarter is the top-right quarter there")
o.window_down()
snap_left()
eq(box(loose), "200,100 800x500", "and still comes back to the place it had before the snap")
o.window_up()
to_right()
eq(loose.monitor.name .. " " .. loose.fullscreen, "RIGHT 1", "a maximized window stays maximized")
o.window_down()
loose.at, loose.size = { x = 1300, y = 150 }, { x = 1700, y = 900 }
to_left()
eq(loose.monitor.name .. " " .. box(loose), "LEFT 2,63 1276x735", "a window too big for the monitor is made to fit inside it")
o.workspace_mode({ workspace = "12", mode = "dwindle" })
monitor_workspace.RIGHT = { id = 12 }
snap_left()
to_right()
eq(loose.monitor.name .. " " .. tostring(workspace_modes.read_box(loose, "karchy-before-snap-at-")), "RIGHT nil", "carried to a tiling workspace it tiles, with no half to come back from")
loose.monitor, loose.workspace = monitors[1], workspace
workspace = { id = 2 }
local tiled_here = open("tiled-here", { floating = false, monitor = monitors[1], at = { x = 10, y = 41 }, size = { x = 1260, y = 749 } })
to_right()
eq(tiled_here.monitor.name, "LEFT", "on a tiling workspace the move action does nothing: the keys swap there")
-- A window floated by hand on a tiling workspace has nothing to swap with:
-- Super+Shift and an arrow carry it to the monitor that way, where it stays
-- floating and keeps its place from the monitor's corner, fitted inside.
local afloat = open("afloat", { floating = true, monitor = monitors[1], at = { x = 300, y = 120 }, size = { x = 640, y = 480 } })
swaps = 0
o.swap_window("l")()
eq(afloat.monitor.name .. " " .. box(afloat) .. " " .. swaps, "LEFT 300,120 640x480 0", "a floating window on a tiling workspace with no monitor that way stays")
o.swap_window("r")()
eq(afloat.monitor.name .. " " .. box(afloat) .. " " .. tostring(afloat.floating) .. " " .. swaps, "RIGHT 1580,120 640x480 true 0", "a floating window on a tiling workspace goes to the monitor that way, not swapped")
afloat.at, afloat.size = { x = 1300, y = 150 }, { x = 1700, y = 900 }
o.swap_window("l")()
eq(afloat.monitor.name .. " " .. box(afloat), "LEFT 2,63 1276x735", "and is made to fit inside the monitor it lands on")
table.remove(stack, select(2, find("afloat")))
table.remove(history, 1)
workspace = { id = 1 }
monitor_workspace.RIGHT = { id = 11 }
swap_answer, second_monitor = { ok = true }, false

-- An unfocused window's title is greyed halfway to its bar (D-279).
eq(workspace_modes.blend("rgb(c0caf5)", "rgb(1a1b26)", 0.5), "rgb(6d738e)", "the inactive title is halfway between the text and the bar")
eq(workspace_modes.blend("rgb(000000)", "rgb(ffffff)", 0.5), "rgb(808080)", "on a light theme too")
eq(workspace_modes.blend("nonsense", "rgb(ffffff)", 0.5), "nonsense", "a color it can't read is left as it is")

-- A window floats again where it last floated, at the size it had (D-275):
-- Super+T, and a workspace set to tile and then to float again. One that
-- never floated gets the mode's size in the middle.
reset()
o.workspace_mode({ workspace = "4", mode = "floating" })
workspace = { id = 4 }
local roamer = app("roamer", { at = { x = 300, y = 200 }, size = { x = 700, y = 400 } })
eq(tagged(roamer, workspace_modes.FLOATED_TAG), true, "the mode claims the window it opened")
roamer.monitor = monitors[1]
o.workspace_mode({ workspace = "4", mode = "dwindle" })
eq(floated[#floated], "roamer off", "the workspace tiles, and so does the window")
roamer.floating, roamer.at, roamer.size = false, { x = 10, y = 41 }, { x = 1260, y = 749 }
o.workspace_mode({ workspace = "4", mode = "floating" })
eq(box(roamer), "300,200 700x400", "floating again, it gets the place and size it had")

roamer.floating, roamer.at, roamer.size = true, { x = 120, y = 90 }, { x = 640, y = 480 }
workspace_modes.remember_floating(roamer)
roamer.floating, roamer.at, roamer.size = false, { x = 10, y = 41 }, { x = 1260, y = 749 }
workspace_modes.place(roamer)
eq(box(roamer), "120,90 640x480", "Super+T: floated again, back where it last floated")

roamer.floating, roamer.fullscreen, roamer.at, roamer.size = true, 1, { x = 0, y = 31 }, { x = 1280, y = 769 }
workspace_modes.remember_floating(roamer)
roamer.fullscreen = 0
workspace_modes.place(roamer)
eq(box(roamer), "120,90 640x480", "a maximized window keeps what it had before, not the whole screen")

roamer.monitor = monitors[2]
workspace_modes.place(roamer)
eq(box(roamer), "1400,90 640x480", "on another monitor it keeps its place from that monitor's corner")
roamer.monitor = { name = "SMALL", x = 0, y = 0, width = 600, height = 400, scale = 1, transform = 0, reserved = { top = 31 } }
workspace_modes.place(roamer)
eq(box(roamer), "2,63 596x335", "and a monitor too small for it fits it into the room there is, its titlebar and border under the bar")

local fresh = app("fresh", { floating = false, at = { x = 10, y = 41 }, size = { x = 1260, y = 749 } })
workspace_modes.place(fresh)
eq(fresh.size.x .. "x" .. fresh.size.y, "819x522", "a window that never floated gets the mode's size")
o.workspace_mode({ workspace = "4", mode = "dwindle" })

-- A window that asks for the keyboard gets it, unless a layer holds the
-- keyboard: a menu, or the screensaver, which the shell draws as such a layer
-- (D-184). The window then stays urgent.
o.fullscreen_game = o.fullscreen_game or function() return false end
local layers = {}
hl.get_layers = function() return layers end
require("default.hypr.activation")
reset()
workspace = { id = 1 }

local left = open("left")
fire("window.urgent", left)
eq(history[1], "left", "a window that asks for the keyboard gets it")
local other = open("other")
layers = { { mapped = true, keyboard_interactivity = 1, namespace = "karchy-screensaver" } }
fire("window.urgent", left)
eq(history[1], "other", "while the screensaver holds the keyboard, a window that asks for it does not take it")
layers = {}
fire("window.urgent", left)
eq(history[1], "left", "with no screensaver it gets it again")

-- An X11 app's modal dialog asks for the keyboard each time the pointer is
-- moved onto its parent: it gets it, and the pointer stays on the parent
-- instead of being put back in the middle of the dialog.
local ruled
for _, rule in ipairs(rules) do
  if rule.match and rule.match.modal and rule.match.xwayland then ruled = rule end
end
eq(ruled and ruled.focus_on_activate, false, "Hyprland leaves an X11 modal dialog's request to karchy")
workspace = { id = 1, visible = true }
local parent = open("parent", { pid = 7, xwayland = true, middle = { x = 600, y = 400 } })
local dialog = open("dialog", { pid = 7, xwayland = true, middle = { x = 640, y = 410 }, tags = { "x11-modal*" } })
pointer = { x = 100, y = 600 }
focus(parent, 1)
fire("window.urgent", dialog)
eq(history[1], "dialog", "a modal dialog takes the keyboard back from its parent")
eq(pointer.x .. " " .. pointer.y, "100 600", "and the pointer stays where the person moved it")
focus(other, 1)
fire("window.urgent", dialog)
eq(pointer.x .. " " .. pointer.y, "640 410", "asked for from another app's window, the pointer goes with the keyboard")
pointer = { x = 100, y = 600 }
fire("window.urgent", parent)
eq(pointer.x .. " " .. pointer.y, "600 400", "as it does for a window that is no dialog")

-- The shell's summon of a window that is already open.
hl.dispatch(o.focus_window("address:other"))
eq(history[1], "other", "a summoned window gets the keyboard")

-- Settings > Appearance > Workspace layout is for every workspace at once
-- (D-159, the user 2026-11-30): the command drops each workspace's own layout
-- and reloads Hyprland, and the pass that follows brings every open window in
-- line, whichever workspace it is on, and leaves a minimized one where it is.
reset()
second_monitor = false
o.workspace_mode({ default = "dwindle" })
workspace_modes.apply()
local first = open("first", { workspace = { id = 1 } })
local second = open("second", { workspace = { id = 7 } })
local hidden = open("hidden", { workspace = { id = -98, name = "special:minimized" }, tags = { "karchy-minimized-from-7" } })
floated = {}
o.workspace_mode({ default = "floating" })
workspace_modes.apply()
table.sort(floated)
eq(table.concat(floated, ", "), "first on, second on", "the windows of every workspace float, and a minimized one waits")
eq(tagged(first, workspace_modes.FLOATED_TAG) and tagged(second, workspace_modes.FLOATED_TAG), true, "and the mode claims them, so they tile again")
hidden.workspace = { id = 7 }
floated = {}
fire("window.move_to_workspace", hidden, hidden.workspace)
eq(table.concat(floated, ", "), "hidden on", "a minimized window floats as it comes back")
floated = {}
o.workspace_mode({ default = "dwindle" })
workspace_modes.apply()
table.sort(floated)
eq(table.concat(floated, ", "), "first off, hidden off, second off", "back to tiling, they all tile")
-- The window the layout is chosen in (Settings, the welcome) stays in front
-- of the ones the mode floats over it.
local chooser = open("chooser", { workspace = { id = 1 }, floating = true })
workspace_modes.apply()
o.workspace_mode({ default = "floating" })
workspace_modes.apply()
eq(order():match("%S+$"), "chooser", "the window in use stays in front of those that float")
o.workspace_mode({ default = "dwindle" })
workspace_modes.apply()
table.remove(stack, select(2, find("chooser")))
table.remove(history, 1)
eq(tagged(first, workspace_modes.FLOATED_TAG) or tagged(second, "karchy-floating-workspace"), false, "and nothing of the floating mode stays on them")


-- A window on a half tiles, is carried to a same-size monitor whose workspace
-- floats and comes back on the half there (D-275): the arrow the other way
-- gives it its earlier place on that monitor, not on the first one.
reset()
monitors[2].width, monitors[2].height = 1280, 800
o.workspace_mode({ workspace = "4", mode = "floating" })
workspace = { id = 4 }
local carried = app("carried", { workspace = { id = 4 } })

snap_left()
o.workspace_mode({ workspace = "4", mode = "dwindle" })
carried.floating, carried.at, carried.size = false, { x = 10, y = 41 }, { x = 1260, y = 749 }
carried.monitor, carried.workspace = monitors[2], { id = 5 }
workspace = { id = 5 }
o.workspace_mode({ workspace = "5", mode = "floating" })
carried.floating = true
snap_right()
eq(carried.at.x >= monitors[2].x, true, "the earlier place is on the monitor the window is on now: " .. box(carried))
eq(carried.monitor.name, monitors[2].name, "and the window stays there")

-- A floating window dragged with the pointer at a screen edge or corner
-- (D-312): the titlebar plugin names the zone and the monitor, and
-- o.drag_snap says where the window would go, snaps it on the drop, and gives
-- a snapped window its earlier size back as a drag starts.
reset()
monitors[2].width, monitors[2].height = 1920, 1080
o.workspace_mode({ workspace = "6", mode = "floating" })
o.workspace_mode({ workspace = "7", mode = "dwindle" })
workspace = { id = 6 }
monitors[1].active_workspace, monitors[2].active_workspace = workspace, { id = 7 }
monitor_workspace.LEFT, monitor_workspace.RIGHT = workspace, { id = 7 }
local dragged = app("dragged", { workspace = workspace })
eq(o.drag_snap("preview", "dragged", "l", "LEFT"), "10 41 625 749", "the left half's frame: the window's box with its titlebar and border")
eq(o.drag_snap("preview", "dragged", "rt", "LEFT"), "645 41 625 369", "a quarter's")
eq(o.drag_snap("preview", "dragged", "max", "LEFT"), "0 31 1280 769", "at the top: the usable area, where Hyprland maximizes a floating window")
config["general.float_gaps"] = { left = -1, right = -1, top = -1, bottom = -1 }
eq(o.drag_snap("preview", "dragged", "max", "LEFT"), "10 41 1260 749", "inside the outer gaps when float_gaps says so")
config["general.float_gaps"] = nil
eq(o.drag_snap("preview", "dragged", "l", "RIGHT"), nil, "nothing over a monitor whose workspace tiles")
eq(o.drag_snap("preview", "dragged", "middle", "LEFT"), nil, "nor for a zone it doesn't know")
eq(o.drag_snap("start", "dragged"), nil, "a drag of a window on no half changes nothing")
eq(box(dragged), "200,100 800x500", "and leaves its size")
eq(o.drag_snap("drop", "dragged", "l", "LEFT"), "snapped", "dropped at the left edge")
eq(box(dragged), "12,73 621x715", "it is on the left half, the same half Super+Left gives")
snap_right()
eq(box(dragged), "200,100 800x500", "and Super+Right brings back what it had before the drag")
o.drag_snap("start", "dragged")
dragged.at = { x = -296, y = 443 }
o.drag_snap("drop", "dragged", "l", "LEFT")
eq(box(dragged), "12,73 621x715", "dropped from partly off the screen, the half is the size Super+Left gives")
snap_right()
eq(box(dragged), "200,100 800x500", "the place as the drag started is the one given back, not where it was let go")
o.drag_snap("start", "dragged")
o.drag_snap("drop", "dragged", "l", "LEFT")
o.drag_snap("drop", "dragged", "lb", "LEFT")
eq(box(dragged), "12,452 621x336", "dropped at the bottom-left corner: the bottom-left quarter")
dragged.at = { x = 400, y = 452 }
eq(o.drag_snap("start", "dragged"), "restored", "a drag of a window still the size of a quarter gives its size back")
eq(box(dragged) .. " " .. tostring(workspace_modes.read_box(dragged, "karchy-before-snap-at-")), "310,370 800x500 nil", "the size from before, at once, and nothing left to give back")
o.drag_snap("drop", "dragged", "max", "LEFT")
eq(dragged.fullscreen, 1, "dropped at the top: maximized")
eq(box(dragged), "200,100 800x500", "from the place it had before the snap, which Hyprland gives back when it is restored")
o.window_down()
monitors[2].active_workspace = workspace
monitor_workspace.RIGHT = workspace
o.drag_snap("drop", "dragged", "r", "RIGHT")
eq(dragged.monitor.name .. " " .. box(dragged), "RIGHT 2247,73 941x995", "dropped at the right edge of the other monitor: its right half")
-- Dragged from one monitor and dropped on the other's edge, the place it had
-- as the drag began comes back on the monitor it was dropped on, from that
-- monitor's corner: whether Hyprland moved it there during the drag or the
-- drop does.
for _, moved_during_drag in ipairs({ true, false }) do
  local crosser = app("crosser", { workspace = workspace })
  o.drag_snap("start", "crosser")
  if moved_during_drag then
    crosser.monitor, crosser.at = monitors[2], { x = 1500, y = 300 }
  end
  o.drag_snap("drop", "crosser", "l", "RIGHT")
  eq(crosser.monitor.name .. " " .. box(crosser), "RIGHT 1292,73 941x995", "dropped on the other monitor's left edge: its left half")
  snap_right()
  eq(crosser.monitor.name .. " " .. box(crosser), "RIGHT 1480,100 800x500",
    "Super+Right gives back the place from before the drag on that monitor" .. (moved_during_drag and ", moved there mid-drag" or ""))
  table.remove(stack, select(2, find("crosser")))
  table.remove(history, 1)
end
-- The plugin tells where the window was before the pointer moved it, and
-- the drag's first motion comes a step later: the place given back is the
-- one from before that step (round 2 found it 9,6 px off).
local stepped = app("stepped", { workspace = workspace, at = { x = 287, y = 303 }, size = { x = 820, y = 544 } })
o.drag_snap("begin", "stepped", "287 303 820 544")
stepped.at = { x = 278, y = 309 }
o.drag_snap("start", "stepped")
o.drag_snap("drop", "stepped", "l", "LEFT")
o.drag_snap("end", "stepped")
snap_right()
eq(box(stepped), "287,303 820x544", "Super+Right gives back the place from before the drag's first step")
-- A half dragged off by one step is still known by its place as the drag
-- began, and gets its earlier size back.
o.drag_snap("drop", "stepped", "l", "LEFT")
o.drag_snap("begin", "stepped", "12 73 621 715")
stepped.at = { x = 21, y = 79 }
eq(o.drag_snap("start", "stepped"), "restored", "a half moved one step gets its size back")
o.drag_snap("end", "stepped")
table.remove(stack, select(2, find("stepped")))
table.remove(history, 1)
-- A window the mode floated, dragged onto a monitor whose workspace tiles,
-- is tiled when it is let go, not under the pointer (round 2: halfway to the
-- shared edge).
floated = {}
local carried_off = app("carried-off", { workspace = workspace, tags = { workspace_modes.FLOATED_TAG .. "*" } })
o.drag_snap("begin", "carried-off", "200 100 800 500")
fire("window.move_to_workspace", carried_off, { id = 7 })
eq(#floated, 0, "carried onto a tiling workspace during a drag, it stays floating")
fire("window.move_to_workspace", carried_off, { id = 6 })
carried_off.workspace = { id = 7 }
o.drag_snap("end", "carried-off")
eq(floated[#floated], "carried-off off", "let go there, it tiles")
floated = {}
o.drag_snap("begin", "carried-off", "200 100 800 500")
o.drag_snap("end", "carried-off")
eq(#floated, 0, "a drag that carried it to no other workspace arranges nothing")
fire("window.move_to_workspace", carried_off, { id = 7 })
eq(#floated, 1, "and a move once the drag is over is arranged at once")
table.remove(stack, select(2, find("carried-off")))
table.remove(history, 1)
local note = open("note", { floating = true, monitor = monitors[1], at = { x = 400, y = 300 }, size = { x = 300, y = 200 }, workspace = workspace })
eq(o.drag_snap("preview", "note", "l", "LEFT"), nil, "a dialog is not snapped")
eq(tostring(o.drag_snap("drop", "note", "l", "LEFT")) .. " " .. box(note), "nil 400,300 300x200", "and stays where it is dropped")
monitors[1].active_workspace, monitors[2].active_workspace = nil, nil
monitor_workspace.LEFT, monitor_workspace.RIGHT = { id = 1 }, { id = 11 }

print(string.format("window-stacking: %d checks passed", checks))
