-- A session Hyprland draws on the processor (llvmpipe: a virtual machine
-- without 3D graphics, a graphics driver that did not load) runs without
-- animations, where each frame of one stutters and keeps a core busy.
-- karchy-hw-renderer marks such a session once it has started and reloads.
--
-- This is karchy's default for that session only. It loads after the theme
-- and before the Settings window's files and ~/.config/hypr, so Settings ›
-- Accessibility › Animation effects turned on there, or a line of your own,
-- wins.
local runtime = os.getenv("XDG_RUNTIME_DIR")
local signature = os.getenv("HYPRLAND_INSTANCE_SIGNATURE")
if runtime and runtime ~= "" and signature and signature ~= "" then
  local mark = io.open(runtime .. "/hypr/" .. signature .. "/karchy-software-rendering", "r")
  if mark then
    mark:close()
    hl.config({ animations = { enabled = false } })
  end
end
