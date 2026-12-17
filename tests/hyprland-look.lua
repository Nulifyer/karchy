-- What karchy's look tells Hyprland: its real default/hypr/looknfeel.lua and
-- glass.lua under a stand-in for Hyprland's `hl` that keeps every option,
-- curve and animation it is given.
--
--   - every animation runs a fifth quicker than Omarchy 4.5's
--   - variable refresh is off, so a display has it only by its own choice in
--     Settings › Displays, and direct scanout is left as Hyprland has it,
--     off: no fullscreen window is handed to the screen directly
--   - Glassy blurs what is behind a see-through surface, and leaves the
--     workspace under an open special workspace sharp
--
--   lua tests/hyprland-look.lua        (from the checkout)

local repo = (arg and arg[0] or ""):match("^(.*)/tests/[^/]*$") or "."
package.path = repo .. "/?.lua;" .. package.path

-- ---- the stand-in

local options = {} -- "misc.vrr" -> value, as hl.get_config names them
local animations = {} -- leaf -> what hl.animation was given
local curves = {} -- name -> true

local function keep(prefix, values)
  for key, value in pairs(values) do
    local name = prefix == "" and key or prefix .. "." .. key
    -- A table with numbered entries is one value (a gradient's colours).
    if type(value) == "table" and value[1] == nil then
      keep(name, value)
    else
      options[name] = value
    end
  end
end

hl = {
  config = function(values) keep("", values) end,
  -- Options this Hyprland has; nothing here is asked about one it lacks.
  get_config = function(name) return options[name] or 0 end,
  curve = function(name) curves[name] = true end,
  animation = function(animation) animations[animation.leaf] = animation end,
}

local failed = false
local function check(what, got, want)
  if got == want then return end
  print("FAIL: " .. what .. ": got " .. tostring(got) .. ", expected " .. tostring(want))
  failed = true
end

-- ---- looknfeel.lua

dofile(repo .. "/default/hypr/looknfeel.lua")

-- Speeds are tenths of a second. Before: Omarchy 4.5's; now: four fifths.
local speeds = {
  global = { 10, 8 },
  border = { 5.39, 4.31 },
  windows = { 3.79, 3.03 },
  windowsIn = { 4.1, 3.28 },
  windowsOut = { 1.49, 1.19 },
  fadeIn = { 1.73, 1.38 },
  fadeOut = { 1.46, 1.17 },
  fade = { 3.03, 2.42 },
  layers = { 3.81, 3.05 },
  layersIn = { 4, 3.2 },
  layersOut = { 1.5, 1.2 },
  fadeLayersIn = { 1.79, 1.43 },
  fadeLayersOut = { 1.39, 1.11 },
}
local timed = 0
for leaf, animation in pairs(animations) do
  if animation.enabled then
    timed = timed + 1
    local speed = speeds[leaf]
    check("the animation " .. leaf .. " is one of the thirteen", speed ~= nil, true)
    if speed then
      check(leaf .. "'s speed", animation.speed, speed[2])
      check(leaf .. " is a fifth quicker, to the hundredth", math.floor(speed[1] * 80 + 0.5) / 100, speed[2])
    end
    check(leaf .. "'s curve is defined", animation.bezier == "default" or curves[animation.bezier] == true, true)
  end
end
check("thirteen animations are timed", timed, 13)
check("a window opening keeps its pop", animations.windowsIn and animations.windowsIn.style, "popin 87%")
check("workspaces change without an animation", animations.workspaces and animations.workspaces.enabled, false)
check("animations are on", options["animations.enabled"], true)

check("variable refresh is off until a display is given it", options["misc.vrr"], 0)
check("no fullscreen window is scanned out directly", options["render.direct_scanout"], nil)
check("no tearing", options["general.allow_tearing"], false)
check("an HDR display follows fullscreen HDR content", options["render.cm_auto_hdr"], 1)
check("no blur without Glassy", options["decoration.blur.enabled"], false)

-- ---- glass.lua, as the Glassy toggles call it

dofile(repo .. "/default/hypr/glass.lua")()
check("Glassy blurs", options["decoration.blur.enabled"], true)
check("Glassy blurs behind menus", options["decoration.blur.popups"], true)
check("the workspace under a special workspace is not blurred", options["decoration.blur.special"], nil)

if failed then os.exit(1) end
print("hyprland-look: ok")
