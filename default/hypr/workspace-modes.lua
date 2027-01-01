-- Workspace modes for karchy-hyprland-workspace-layout-toggle.
--
-- Hyprland has dwindle and scrolling as tiled layouts, but nothing that floats a
-- whole workspace: it reports a workspace's `tiledLayout` and takes an unknown
-- layout name in silence, falling back to dwindle. So floating is applied to the
-- windows themselves.
--
-- Ending the mode has to tile the windows the mode floated and only those, so
-- each one is tagged. The tag lives on the window: it dies with it, follows it
-- between workspaces, and survives the config reload that a monitor being
-- plugged in performs, none of which a table on this side would do.
--
-- Every window on a floating workspace also carries a second tag, whether the
-- mode floated it or it was floating already. Titlebars, shadows, and full
-- opacity follow that tag, so a dialog on a floating workspace can be dragged by
-- its titlebar too, and a window carried out to a tiled one loses it.

require("default.hypr.helpers")
local paths = require("default.hypr.paths")
local plugin_abi = require("default.hypr.plugin-abi")

local FLOATED_TAG = "karchy-mode-floated"
local WORKSPACE_TAG = "karchy-floating-workspace"
-- A window that draws its own title bar (a GTK header bar, an Electron app's
-- frame, Firefox's tab strip) gets none of karchy's, as on Windows (D-210).
-- The titlebar plugin works out which windows those are and tags them.
local OWN_TITLEBAR_TAG = "karchy-own-titlebar"
local OPENED_TAG = "karchy-mode-opened"
-- Where a window was and how big while it last floated, so it floats there
-- again: x and y from its monitor's corner, width and height (D-275).
local FLOATED_AT = "karchy-floated-at-"
local OPEN_RULE = "karchy-floating-open-"
local OWN_SIZE_RULE = "karchy-floating-own-size-"
local LAST_WORKSPACE = 2147483647
-- Built on this computer for the installed Hyprland, by the package's pacman
-- hook (/usr/lib/karchy-hyprland-titlebars/build, D-227).
local TITLEBARS_DIR = "/var/lib/karchy-hyprland-titlebars"
local TITLEBARS = TITLEBARS_DIR .. "/titlebars.so"

local M = {}

local modes = {}
local default_mode = nil
local watching = false
-- Set up once per config load, on the first floating workspace.
local floating_ready = false
local set_up_floating
local cascade = 0
local open_rules = 0
local own_size_rules = 0

local function set_floating(window, floating)
  hl.dispatch(hl.dsp.window.float({ action = floating and "on" or "off", window = window }))
end

local function set_claimed(window, claimed)
  hl.dispatch(hl.dsp.window.tag({ tag = (claimed and "+" or "-") .. FLOATED_TAG, window = window }))
end

local function set_on_floating_workspace(window, on)
  hl.dispatch(hl.dsp.window.tag({ tag = (on and "+" or "-") .. WORKSPACE_TAG, window = window }))
end

local function claimed()
  local addresses = {}

  for _, window in ipairs(hl.get_windows({ tag = FLOATED_TAG })) do
    addresses[window.address] = true
  end

  return addresses
end

-- Special workspaces, such as the scratchpad, and named ones, which report a
-- negative id, keep whatever state a window arrived with.
local function floating_workspace(id)
  id = tonumber(id)

  if not id or id < 1 then
    return false
  end

  local mode = modes[tostring(id)]
  if mode then
    return mode == "floating"
  end

  return default_mode == "floating"
end

local function anything_floats()
  if default_mode == "floating" then
    return true
  end

  for _, mode in pairs(modes) do
    if mode == "floating" then
      return true
    end
  end

  return false
end

-- The part of a monitor windows may use, in layout coordinates: the monitor
-- without what the bar and other panels reserve. Rounded as Hyprland rounds
-- it: a fractional scale is a 32-bit float, and 2560 / 1.6 comes out just
-- under 1600.
local function work_area(monitor)
  if not monitor or not monitor.width then
    return nil
  end

  local width = math.floor(monitor.width / monitor.scale + 0.5)
  local height = math.floor(monitor.height / monitor.scale + 0.5)

  if (monitor.transform or 0) % 2 == 1 then
    width, height = height, width
  end

  local reserved = monitor.reserved or {}
  local left, top = math.floor(reserved.left or 0), math.floor(reserved.top or 0)

  return {
    x = (monitor.x or 0) + left,
    y = (monitor.y or 0) + top,
    w = width - left - math.floor(reserved.right or 0),
    h = height - top - math.floor(reserved.bottom or 0),
  }
end

-- A place and size kept on a window, in a tag: it goes with the window,
-- dies with it, and survives a config reload. The numbers are x, y, width and
-- height, a negative one written n12. snap.lua keeps one too.
local function box_tag(window, prefix)
  for _, name in ipairs(window.tags or {}) do
    if name:sub(1, #prefix) == prefix then
      return name
    end
  end
  return nil
end

function M.read_box(window, prefix)
  local name = box_tag(window, prefix)
  if not name then
    return nil
  end

  local numbers = {}
  for sign, digits in name:sub(#prefix + 1):gmatch("(n?)(%d+)") do
    table.insert(numbers, (sign == "n" and -1 or 1) * tonumber(digits))
  end
  if #numbers ~= 4 then
    return nil
  end
  return { x = numbers[1], y = numbers[2], w = numbers[3], h = numbers[4] }
end

function M.forget_box(window, prefix)
  local name = box_tag(window, prefix)
  if name then
    hl.dispatch(hl.dsp.window.tag({ tag = "-" .. name, window = window }))
  end
end

function M.keep_box(window, prefix, box)
  M.forget_box(window, prefix)

  local words = {}
  for _, number in ipairs({ box.x, box.y, box.w, box.h }) do
    number = math.floor(number)
    table.insert(words, (number < 0 and "n" or "") .. math.abs(number))
  end
  hl.dispatch(hl.dsp.window.tag({ tag = "+" .. prefix .. table.concat(words, "_"), window = window }))
end

-- A floating window about to tile keeps where it is and its size, from its
-- monitor's corner, for the next time it floats. A maximized or fullscreen
-- window's own place is not on screen to keep, so it keeps what it had.
local function remember_floating(window)
  if not (window.floating and window.at and window.size and window.monitor) then
    return
  end
  if (window.fullscreen or 0) ~= 0 then
    return
  end

  M.keep_box(window, FLOATED_AT, {
    x = window.at.x - (window.monitor.x or 0),
    y = window.at.y - (window.monitor.y or 0),
    w = window.size.x,
    h = window.size.y,
  })
end

M.remember_floating = remember_floating

local function clamp(value, low, high)
  return math.max(low, math.min(value, math.max(low, high)))
end

-- Gives a window a place and size, from the corner of the monitor it is on,
-- made to fit inside that monitor's usable area.
local function fit(window, box, area)
  -- Inside its border, and with room for its titlebar under the bar.
  local border = tonumber(hl.get_config("general.border_size")) or 0
  local titlebar = M.titlebar_height(window)
  local left, top = area.x + border, area.y + titlebar + border
  local w = math.min(box.w, area.w - 2 * border)
  local h = math.min(box.h, area.h - titlebar - 2 * border)
  local x = clamp((window.monitor.x or 0) + box.x, left, area.x + area.w - border - w)
  local y = clamp((window.monitor.y or 0) + box.y, top, area.y + area.h - border - h)

  -- Hyprland resizes a floating window around its middle, so the place is
  -- set after the size.
  hl.dispatch(hl.dsp.window.resize({ x = w, y = h, relative = false, window = window }))
  hl.dispatch(hl.dsp.window.move({ x = x, y = y, relative = false, window = window }))
end

-- A floating window carried to another monitor keeps its place from the
-- monitor's corner, as Hyprland moves it, and fits inside the new one.
function M.fit(window, box)
  local area = work_area(window.monitor)
  if area then
    fit(window, box, area)
  end
end

-- A window that has floated before gets that place and size back, on the
-- monitor it is on now and inside its usable area.
local function place_again(window, area)
  local box = M.read_box(window, FLOATED_AT)
  if not box then
    return false
  end

  fit(window, box, area)
  return true
end

-- A window the mode floats gets the place and size it had when it last
-- floated (D-275). One that never floated opens at a comfortable size in the
-- middle of its monitor, each one stepped from the last so a workspace floated
-- all at once does not leave every window stacked exactly on the one beneath it.
local function place(window)
  local area = work_area(window.monitor)
  if not area then
    return
  end

  if place_again(window, area) then
    return
  end

  hl.dispatch(hl.dsp.window.resize({
    x = math.min(1100, math.floor(area.w * 0.64)),
    y = math.min(760, math.floor(area.h * 0.68)),
    relative = false,
    window = window,
  }))
  hl.dispatch(hl.dsp.window.center({ window = window }))

  cascade = (cascade + 1) % 5
  hl.dispatch(hl.dsp.window.move({ x = cascade * 24 - 48, y = cascade * 24 - 48, relative = true, window = window }))
end

-- A window already floating on its own account -- an app with a float rule of
-- its own, a dialog, one popped out with SUPER + T -- is left unclaimed, so it
-- is still floating when the mode ends. A fullscreen window is left as it is.
--
-- Every tiled window is claimed before any of them is floated: floating one
-- member of a group floats the rest, and a single pass would then find those
-- already floating and leave them to be stranded when the mode ends.
local function float_for_mode(windows)
  local claiming = {}

  for _, window in ipairs(windows) do
    set_on_floating_workspace(window, true)

    if not window.floating and (window.fullscreen or 0) == 0 then
      set_claimed(window, true)
      table.insert(claiming, window)
    end
  end

  for _, window in ipairs(claiming) do
    set_floating(window, true)
    place(window)
  end

  -- Each one floated comes to the front, over the window being used: the
  -- Settings or Welcome window the layout was just chosen in would go behind
  -- the others. It has the keyboard, so it is in front (stacking.lua).
  if #claiming > 0 and M.bring_to_front then
    for _, window in ipairs(windows) do
      if window.active then
        M.bring_to_front(window)
      end
    end
  end
end

-- A pinned window is one the user asked to keep above everything, and tiling it
-- would unpin it as well, so the mode leaves it be.
local function tile_for_mode(window, mine)
  set_on_floating_workspace(window, false)

  if not mine[window.address] or window.pinned then
    return
  end

  remember_floating(window)
  set_claimed(window, false)
  set_floating(window, false)
end

-- The floating workspaces as ranges of ids, for window rules to match.
local function floating_ranges()
  local ranges = {}

  if default_mode == "floating" then
    local tiled = {}
    for id, mode in pairs(modes) do
      local n = tonumber(id)
      if n and n >= 1 and mode ~= "floating" then
        table.insert(tiled, n)
      end
    end
    table.sort(tiled)

    local from = 1
    for _, n in ipairs(tiled) do
      if n > from then
        table.insert(ranges, { from, n - 1 })
      end
      from = n + 1
    end
    table.insert(ranges, { from, LAST_WORKSPACE })
  else
    for id, mode in pairs(modes) do
      local n = tonumber(id)
      if n and n >= 1 and mode == "floating" then
        table.insert(ranges, { n, n })
      end
    end
    table.sort(ranges, function(a, b) return a[1] < b[1] end)
  end

  return ranges
end

-- The size the mode gives a window, and where it opens: centered, and stepped
-- from the last one so windows opened one after another do not stack exactly
-- on each other. The window's own size is not settled when the rule places it,
-- so the position is worked out from the size the rule gives it.
local OPEN_WIDTH = "min(1100,monitor_w*0.64)"
local OPEN_HEIGHT = "min(760,monitor_h*0.68)"

local function open_position()
  local step = cascade * 24 - 48
  return string.format("(monitor_w-%s)/2+(%d) (monitor_h-%s)/2+(%d)", OPEN_WIDTH, step, OPEN_HEIGHT, step)
end

-- Matches every window that would tile: not those of apps with float rules of
-- their own, directly or through a tag a float rule matches, and not the ones
-- Hyprland floats itself because they belong to another window or cannot be
-- resized (a dialog). `float` is read before any rule has floated the window.
local function not_floating_on_their_own(match)
  match.float = false
  local floating = o.floating_apps or { class = {}, title = {}, tags = {}, tagged = {} }
  local excluded = { class = {}, title = {} }
  for _, key in ipairs({ "class", "title" }) do
    for _, pattern in ipairs(floating[key]) do
      table.insert(excluded[key], pattern)
    end
  end
  for tag in pairs(floating.tags) do
    for _, tagged in ipairs(floating.tagged[tag] or {}) do
      table.insert(excluded[tagged.key], tagged.pattern)
    end
  end
  -- Windows with a size of their own have a rule of their own below. They
  -- are left out by their class, which only karchy's windows have (and
  -- Steam's, whose others float by a rule): a rule can't say "not this class with this title", and a title
  -- alone ("Settings") would leave out another app's window of that name.
  local seen = {}
  for _, own in ipairs(o.own_size_apps or {}) do
    local key = own.class and "class" or "title"
    if type(own[key]) == "string" and not seen[key .. own[key]] then
      seen[key .. own[key]] = true
      table.insert(excluded[key], own[key])
    end
  end

  for _, key in ipairs({ "class", "title" }) do
    local patterns = excluded[key]
    if #patterns > 0 then
      local alternatives = {}
      for _, pattern in ipairs(patterns) do
        table.insert(alternatives, "(?:" .. pattern .. ")")
      end
      match[key] = "negative:" .. table.concat(alternatives, "|")
    end
  end
  return match
end

-- A window opening on a floating workspace floats from its first frame, at the
-- size the mode gives it, so it pops in from its own middle the way a tiled
-- window does, instead of opening tiled and shrinking into place. Dialogs,
-- and apps with float rules of their own, float on their own account and are
-- left to it, at their own size and outside the mode's claim.
--
-- karchy's own windows (o.own_size_window) are app windows too, claimed by
-- the mode like the rest, so they tile again when the workspace does or when
-- they are carried to one that tiles; they only open at their own size, in
-- the middle.
local function sync_open_rules()
  local ranges = floating_ranges()
  local own = o.own_size_apps or {}
  local used = 0

  for _, range in ipairs(ranges) do
    for _, app in ipairs(own) do
      used = used + 1
      hl.window_rule({
        name = OWN_SIZE_RULE .. used,
        enabled = true,
        match = {
          class = app.class,
          title = app.title,
          workspace = string.format("r[%d-%d]", range[1], range[2]),
          float = false,
        },
        float = true,
        size = string.format("min(%d,monitor_w*0.85) min(%d,monitor_h*0.85)", app.size[1], app.size[2]),
        center = true,
        tag = "+" .. OPENED_TAG,
      })
    end
  end

  for i = used + 1, own_size_rules do
    hl.window_rule({ name = OWN_SIZE_RULE .. i, enabled = false })
  end

  own_size_rules = math.max(own_size_rules, used)

  for i, range in ipairs(ranges) do
    hl.window_rule({
      name = OPEN_RULE .. i,
      enabled = true,
      match = not_floating_on_their_own({ workspace = string.format("r[%d-%d]", range[1], range[2]), modal = false }),
      float = true,
      size = OPEN_WIDTH .. " " .. OPEN_HEIGHT,
      move = open_position(),
      tag = "+" .. OPENED_TAG,
    })
  end

  for i = #ranges + 1, open_rules do
    hl.window_rule({ name = OPEN_RULE .. i, enabled = false })
  end

  open_rules = math.max(open_rules, #ranges)
end

-- Personal rules can follow saved workspace modes in hyprland.lua. Keep the
-- exclusions current before their first window opens, including tag rules.
o.floating_apps_changed = sync_open_rules

M.not_floating_on_their_own = not_floating_on_their_own
M.floating_workspace = floating_workspace
M.work_area = work_area
M.OPEN_WIDTH = OPEN_WIDTH
M.OPEN_HEIGHT = OPEN_HEIGHT
M.FLOATED_TAG = FLOATED_TAG
M.OPENED_TAG = OPENED_TAG

-- A rule's tag leaves with the rule, and the open rule stops matching a window
-- the moment it has floated it, so a window the rule floated is claimed for
-- good as it opens, and the mode tiles it again when it ends.
local function claim_opened(window)
  if o.tagged_at_open(window, OPENED_TAG) then
    set_claimed(window, true)
    -- The next window the rule opens steps on from this one.
    cascade = (cascade + 1) % 5
    sync_open_rules()
  end
end

-- The workspace is passed in when a window is still on its way to it.
local function arrange(windows, workspace)
  local floating = {}
  local mine = claimed()

  for _, window in ipairs(windows) do
    local id = tonumber(workspace and workspace.id or (window.workspace and window.workspace.id))

    if id and id >= 1 then
      if floating_workspace(id) then
        table.insert(floating, window)
      else
        tile_for_mode(window, mine)
      end
    end
  end

  float_for_mode(floating)
end

-- A window being dragged with the pointer is arranged when it is let go, not
-- as the drag carries it onto another monitor's workspace, which would tile
-- it under the pointer (D-312). The titlebar plugin says when a drag begins
-- and ends (snap.lua's o.drag_snap). By address: whether the drag has carried
-- it to another workspace.
local dragging = {}

function M.drag_began(address)
  dragging[address] = false
end

function M.drag_ended(address)
  local carried = dragging[address]
  dragging[address] = nil
  if carried then
    -- The drop is still being handled; let it land first, as a move.
    hl.timer(function()
      local window = hl.get_window("address:" .. address)
      if window and window.mapped then
        arrange({ window })
      end
    end, { type = "oneshot", timeout = 1 })
  end
end

-- Overlapping windows are placed with the pointer, so a floating workspace
-- focuses on click rather than on hover. Every other workspace keeps the user's
-- own setting.
local input = {}
local input_watching = false
-- Another part of the config can ask for the same on a workspace of its own
-- choosing (games.lua: a workspace where windows sit above a fullscreen game).
local click_to_focus = {}

local function update_input()
  local workspace = hl.get_active_workspace()
  local active = workspace ~= nil and floating_workspace(workspace.id)

  if workspace ~= nil and not active then
    for _, wants in ipairs(click_to_focus) do
      if wants(workspace) then
        active = true
        break
      end
    end
  end

  if active == input.floating then
    return
  end

  input.floating = active

  -- float_switch_override_focus moves the focus when the pointer goes from a
  -- floating window to a tiled one whatever follow_mouse says, which is what
  -- leaving a window above a fullscreen game does.
  hl.config({
    input = {
      follow_mouse = active and 0 or input.follow_mouse,
      float_switch_override_focus = active and 0 or input.float_switch_override_focus,
    },
  })
end

local function watch_input()
  if input_watching then
    return
  end

  input_watching = true

  input.follow_mouse = hl.get_config("input.follow_mouse")
  input.float_switch_override_focus = hl.get_config("input.float_switch_override_focus")

  hl.on("workspace.active", update_input)
  hl.on("monitor.focused", update_input)
end

-- `wants(workspace)` says whether that workspace focuses on click. Returns the
-- function to call when its answer may have changed.
function M.click_to_focus(wants)
  table.insert(click_to_focus, wants)
  watch_input()
  return update_input
end

-- Windows arrive by opening and by being carried in, and a window rule only ever
-- fires for the first. One carried back out gives up the floating the mode gave
-- it rather than staying floating somewhere that tiles.
local function watch()
  if watching then
    return
  end

  watching = true

  watch_input()

  hl.on("window.open", function(window)
    claim_opened(window)
    arrange({ window })
  end)

  -- A move is still being committed when this fires, and changing the window's
  -- floating state underneath it loses the move. Let it land first.
  hl.on("window.move_to_workspace", function(window, workspace)
    if window and dragging[window.address] ~= nil then
      dragging[window.address] = true
      return
    end
    hl.timer(function()
      arrange({ window }, workspace)
    end, { type = "oneshot", timeout = 1 })
  end)

  -- A fullscreen window is left as it is, so it is arranged once it comes back
  -- out: a tiled one leaving fullscreen on a floating workspace floats then.
  hl.on("window.fullscreen", function(window)
    hl.timer(function()
      arrange({ window })
    end, { type = "oneshot", timeout = 1 })
  end)

end

function o.workspace_mode(spec)
  watch()

  -- The default for every workspace that has no mode of its own, chosen under
  -- Appearance > Workspace Layout. A tiled default is Hyprland's own
  -- layout; a floating one is arranged once the saved modes have all loaded.
  if spec.default then
    default_mode = spec.default
    if spec.default ~= "floating" then
      hl.config({ general = { layout = spec.default } })
    end
    sync_open_rules()
    if anything_floats() then
      set_up_floating()
    end
    return
  end

  local workspace = tostring(spec.workspace)

  -- Floating keeps whatever tiled layout the workspace had, so nothing has to be
  -- chosen for it on the way back out.
  if spec.mode ~= "floating" then
    hl.workspace_rule({ workspace = workspace, layout = spec.mode })
  end

  modes[workspace] = spec.mode

  if anything_floats() then
    set_up_floating()
  end

  arrange(hl.get_workspace_windows(workspace))
  sync_open_rules()
  update_input()
end

-- Two "rgb(rrggbb)" colors mixed: `amount` of the way from the first to the
-- second.
function M.blend(from, to, amount)
  local a, b = from:match("(%x%x%x%x%x%x)"), to:match("(%x%x%x%x%x%x)")
  if not (a and b) then
    return from
  end

  local mixed = {}
  for i = 1, 5, 2 do
    local x, y = tonumber(a:sub(i, i + 1), 16), tonumber(b:sub(i, i + 1), 16)
    table.insert(mixed, string.format("%02x", math.floor(x + (y - x) * amount + 0.5)))
  end
  return "rgb(" .. table.concat(mixed) .. ")"
end

local function theme_colors()
  local colors = {}
  -- karchy-theme-set writes the current theme under ~/.local/state whatever
  -- XDG_STATE_HOME says, and Hyprland loads the theme's own config from there.
  local file = io.open(paths.home .. "/.local/state/karchy/current/theme/colors.toml", "r")

  if file then
    for line in file:lines() do
      local key, value = line:match('^%s*([%w_]+)%s*=%s*"#(%x%x%x%x%x%x)"')
      if key then
        colors[key] = "rgb(" .. value .. ")"
      end
    end

    file:close()
  end

  local background = colors.background or "rgb(1a1b26)"
  -- A titlebar in the window's own background color runs into the window, so it
  -- takes the theme's raised surface. Themes that make that the background too
  -- fall back to their selection color.
  local titlebar = colors.lighter_background
  if not titlebar or titlebar == background then
    titlebar = colors.selection or background
  end

  local foreground = colors.foreground or "rgb(c0caf5)"

  -- Where a dragged window will snap: the theme's text color, faint, inside
  -- an outline in its accent, as COSMIC draws it (D-312).
  local accent = colors.accent or foreground

  return {
    background = background,
    foreground = foreground,
    titlebar = titlebar,
    snap_fill = (foreground:gsub("^rgb%((%x+)%)$", "rgba(%140)")),
    snap_outline = accent,
    -- The title of a window without the keyboard, halfway to its bar, as
    -- Windows and COSMIC grey it.
    inactive_title = M.blend(foreground, titlebar, 0.5),
  }
end

-- Titlebars come from karchy-hyprland-titlebars (D-60), loaded as the session
-- starts and kept: Hyprland unloads a plugin the config stops asking for.
-- Hyprland reloads the config once a plugin is in, which is the pass that finds
-- its options here. It draws a bar only on windows tagged as on a floating
-- workspace.
--
-- A Hyprland plugin loads only into the Hyprland build it was made for: the
-- same commit and the same minor versions of the libraries Hyprland was built
-- against (its "Version ABI string", hyprctl version). A plugin built for
-- another one is refused with an error on screen. The package's hook builds
-- it on this computer whenever Hyprland changes (D-227) and records the ABI
-- string it was built for (hyprland-abi); the running Hyprland's is the one
-- its installed headers give, as long as it was started after that Hyprland
-- was installed (its instance signature carries its start time). Otherwise,
-- after a Hyprland update until the next sign-in, or when the build failed,
-- floating windows go without titlebars rather than failing to load the
-- plugin.
local titlebars_ok = nil

local function read_file(path)
  local file = io.open(path, "r")
  if not file then
    return nil
  end
  local text = file:read("a")
  file:close()
  return text
end

-- What to tell the person when the titlebars can't load into this session
-- (karchy-hyprland-titlebars-notice, D-217, D-227): the Hyprland build they
-- are off for. Nil while they can, and while the session runs a Hyprland
-- older than the installed one, which a restart replaces.
local titlebars_off = nil

local function titlebars_installed()
  if titlebars_ok ~= nil then
    return titlebars_ok
  end
  titlebars_ok = false
  -- The running Hyprland is the installed one: same commit, and started after
  -- it was installed (a Hyprland rebuilt for new libraries keeps its commit).
  local commit, started = (os.getenv("HYPRLAND_INSTANCE_SIGNATURE") or ""):match("^(%x+)_(%d+)_")
  local installed_commit = (read_file("/usr/include/hyprland/src/version.h") or ""):match('#define%s+GIT_COMMIT_HASH%s+"(%x+)"')
  local pipe = io.popen("stat -c %Y /usr/bin/Hyprland 2>/dev/null")
  local installed = pipe and tonumber(pipe:read("l") or "")
  if pipe then
    pipe:close()
  end
  if not commit or not installed_commit or installed_commit:sub(1, #commit) ~= commit
    or not installed or tonumber(started) < installed then
    return false
  end
  -- Nothing to say without the package (its build script).
  if not read_file("/usr/lib/karchy-hyprland-titlebars/build") then
    return false
  end
  -- Built for this Hyprland: the build on this computer (none while it
  -- failed, or before it ran).
  local built_for = (read_file(TITLEBARS_DIR .. "/hyprland-abi") or ""):match("^%s*(%S+)%s*$")
  local abi = plugin_abi.installed()
  if not built_for or built_for ~= abi then
    titlebars_off = abi or (installed_commit .. "_" .. installed)
    return false
  end
  titlebars_ok = true
  return true
end

local function titlebars_notice(build)
  hl.exec_cmd("karchy-hyprland-titlebars-notice " .. o.shell_quote(build))
end

-- Apps that say nothing about their title bar, by window class: true for one
-- that draws its own (no bar from karchy), false for one that draws none.
M.OWN_TITLEBAR_BY_CLASS = {
  -- imv asks for no decoration and draws none.
  ["^imv$"] = false,
  -- Steam is an X11 app with its own title bar and buttons.
  ["^steam$"] = true,
}

local titlebars_ready = false

local function titlebars()
  if titlebars_ready then
    return
  end
  if not titlebars_installed() then
    if titlebars_off then
      titlebars_notice(titlebars_off)
      titlebars_off = nil
    end
    return
  end
  titlebars_ready = true

  hl.plugin.load(TITLEBARS)

  if not hl.plugin.hyprbars then
    titlebars_notice(plugin_abi.installed() or "unknown")
    return
  end

  local colors = theme_colors()
  local window = [[window = "address:%WINDOW%"]]
  local maximize = "hyprctl dispatch 'hl.dsp.window.fullscreen({ mode = \"maximized\", action = \"toggle\", " .. window .. " })'"
  local minimize = "karchy-hyprland-window-minimize %WINDOW%"

  hl.config({
    plugin = {
      hyprbars = {
        enabled = true,
        workspace_tag = WORKSPACE_TAG,
        bar_height = 30,
        bar_color = colors.titlebar,
        col = { text = colors.foreground },
        bar_text_font = "sans-serif", -- window titles are text for reading (D-149)
        bar_text_size = 12,
        bar_text_weight = "normal",
        bar_text_align = "left",
        bar_buttons_alignment = "right",
        bar_part_of_window = true,
        bar_precedence_over_border = true,
        bar_padding = 10,
        bar_button_padding = 8,
        button_rounding = 0,
        icon_on_hover = false,
        inactive_button_color = colors.titlebar,
        on_double_click = maximize,
      },
    },
  })

  -- An update installs the new plugin beside this config, but the session
  -- keeps the plugin it loaded until Hyprland starts again. That one knows
  -- neither the options below nor button shapes, and would report an error.
  local known, current = pcall(hl.get_config, "plugin.hyprbars.own_titlebar_tag")
  local shapes = known and current ~= nil

  if shapes then
    hl.config({
      plugin = {
        hyprbars = {
          -- A window with its own title bar: its minimize and maximize
          -- buttons, and a double-click on its title bar, do what karchy's
          -- would.
          own_titlebar_tag = OWN_TITLEBAR_TAG,
          on_client_minimize = minimize,
          on_client_maximize = maximize,
        },
      },
    })
  end

  -- A floating window dragged with the pointer at a screen edge or corner
  -- shows where it will go and snaps there when let go (D-312); snap.lua's
  -- o.drag_snap works out where. A session still running the plugin from
  -- before has no such options.
  local snap_known, snap_current = pcall(hl.get_config, "plugin.hyprbars.snap_handler")
  if snap_known and snap_current ~= nil then
    hl.config({
      plugin = {
        hyprbars = {
          snap_handler = "o.drag_snap",
          snap_fill_color = colors.snap_fill,
          snap_border_color = colors.snap_outline,
          snap_border_size = 2,
        },
      },
    })
  end

  -- The three are drawn as one set of shapes, not as a font's characters:
  -- the same size, on one line (D-210).
  for _, button in ipairs({
    { shape = "close", icon = "×", action = "hyprctl dispatch 'hl.dsp.window.close({ " .. window .. " })'" },
    { shape = "maximize", icon = "□", action = maximize },
    -- Minimized windows come back from the bar's minimized indicator, Super + Shift + M or Alt + Tab.
    { shape = "minimize", icon = "−", action = minimize },
  }) do
    hl.plugin.hyprbars.add_button({
      bg_color = colors.titlebar,
      fg_color = colors.foreground,
      size = 20,
      shape = shapes and button.shape or nil,
      icon = button.icon,
      action = button.action,
    })
  end

  -- The window with the keyboard is the one whose title reads in full; the
  -- others' are greyed, as on Windows (D-279). Hyprland works the rule out
  -- again whenever the keyboard moves.
  o.window({ tag = WORKSPACE_TAG, focus = false }, { ["hyprbars:title_color"] = colors.inactive_title })

  -- Who draws the title bar is what the app tells Hyprland. These are the
  -- apps that tell it nothing and are known the other way. The rules exist
  -- only once the plugin is loaded, so they are made here.
  for class, own in pairs(M.OWN_TITLEBAR_BY_CLASS) do
    o.window({ class = class }, { ["hyprbars:no_bar"] = own })
  end
  -- Task manager's summary view is dragged by any part of it, and has its
  -- buttons under the pointer.
  o.window({ class = "^karchy-shell$", title = "^Task manager summary$" }, { ["hyprbars:no_bar"] = true })
end

-- How much room a titlebar takes above its window: nothing while the plugin
-- is not loaded or not drawing, and nothing above a window that draws its own.
-- For snap.lua, which places windows itself.
function M.titlebar_height(window)
  if not hl.plugin.hyprbars or hl.get_config("plugin.hyprbars.enabled") ~= true then
    return 0
  end
  if window and o.window_tagged(window, OWN_TITLEBAR_TAG) then
    return 0
  end

  return tonumber(hl.get_config("plugin.hyprbars.bar_height")) or 0
end

-- Runs once every saved mode has loaded. A reload is a fresh start on this side
-- but not for the windows, so each one is brought in line with the modes as they
-- now stand: moving the default away from floating has to give back what it
-- floated, even though nothing names those workspaces any more.
-- Also used by SUPER + T: a window floated from tiling would otherwise keep
-- its tiled size, which on a lone window is the whole screen. It floats where
-- it last floated, or at the mode's size in the middle.
M.place = place
M.FLOATED_AT = FLOATED_AT

function M.apply()
  -- A default that no longer floats can leave no saved mode at all to start the
  -- watchers, while the windows it floated still carry its tags.
  local leftovers = #hl.get_windows({ tag = FLOATED_TAG }) > 0 or #hl.get_windows({ tag = WORKSPACE_TAG }) > 0

  if anything_floats() or leftovers then
    watch()
  end

  if watching then
    arrange(hl.get_windows())
    update_input()
  end

  if anything_floats() then
    set_up_floating()
  end

  -- The plugin is in on every session, not only one where something floats:
  -- it draws a bar only on a floating workspace, but it is also what makes the
  -- Minimize and Maximize buttons of an app's own title bar work, and GTK apps
  -- show those on every workspace (D-210).
  titlebars()
end

-- What floating workspaces need on top of the rest of the config: shadows,
-- opaque windows, and titlebars. Run while the config loads when something
-- floats already, and otherwise the moment a workspace starts floating, so
-- Super + L brings titlebars without reloading Hyprland.
set_up_floating = function()
  if floating_ready then
    return
  end
  floating_ready = true

  -- Overlapping windows need depth to tell apart, and a translucent window over
  -- another is hard to read.
  if not hl.get_config("decoration.shadow.enabled") then
    hl.config({ decoration = { shadow = { enabled = true, range = 16, render_power = 3, color = "rgba(00000035)" } } })
    o.window(".*", { no_shadow = true })
    o.window({ tag = WORKSPACE_TAG }, { no_shadow = false })
  end

  o.window({ tag = WORKSPACE_TAG }, { opacity = "1.0 override 1.0 override" })

  titlebars()
end

return M
