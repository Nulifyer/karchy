-- The "Version ABI string" a Hyprland plugin is checked against (D-217): what
-- __hyprland_api_get_client_hash() in Hyprland's PluginAPI.hpp returns,
-- worked out from the installed headers. The format string and its arguments
-- are read from that function, not written down here, so a Hyprland that
-- changes the format still gives the right string: 0.58 drops "_hlg_"
-- (hyprwm/Hyprland#16889). The titlebars package records the same string by
-- compiling that function (packaging/pkgbuilds/karchy-hyprland-titlebars/
-- hyprland-abi.sh); tests/plugin-abi.sh checks the two agree.

local M = {}

-- Hyprland's stripPatch: a version without its last ".part".
local function strip_patch(version)
  return version:match("^(.*)%.[^.]*$") or version
end

-- PLUGIN_API and VERSION_H are the texts of src/plugins/PluginAPI.hpp and
-- src/version.h. Nil when the function or a value it names isn't there.
function M.from_headers(plugin_api, version_h)
  if not plugin_api or not version_h then
    return nil
  end
  local defines = {}
  for name, value in version_h:gmatch('#define%s+([%w_]+)%s+"([^"]*)"') do
    defines[name] = value
  end
  local body = plugin_api:match("__hyprland_api_get_client_hash%(%)%s*{(.-)\n}")
  local format, args = (body or ""):match('std::format%(%s*"([^"]*)"%s*,(.-)%);')
  if not format then
    return nil
  end
  local values = {}
  for raw in args:gmatch("[^,]+") do
    local arg = raw:match("^%s*(.-)%s*$")
    local stripped = arg:match("^stripPatch%(%s*([%w_]+)%s*%)$")
    local value = defines[stripped or arg]
    if not value or not (stripped or arg:match("^[%w_]+$")) then
      return nil
    end
    values[#values + 1] = stripped and strip_patch(value) or value
  end
  local used = 0
  local text = format:gsub("{}", function()
    used = used + 1
    return values[used] or ""
  end)
  if used ~= #values then
    return nil
  end
  return text
end

-- The string for the Hyprland whose headers are under ROOT (/usr/include/hyprland).
function M.installed(root)
  root = root or "/usr/include/hyprland"
  local function read(path)
    local file = io.open(path, "r")
    if not file then
      return nil
    end
    local text = file:read("a")
    file:close()
    return text
  end
  return M.from_headers(read(root .. "/src/plugins/PluginAPI.hpp"), read(root .. "/src/version.h"))
end

return M
