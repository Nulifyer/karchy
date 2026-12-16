#!/bin/bash
# karchy-hyprland-window-minimize against a stand-in hyprctl: the window is
# tagged with the workspace it came from and moved to the hidden workspace,
# and the focus goes back to the workspace in view without the pointer moving.
# What the command hands Hyprland to run is run here, in Lua, under a stand-in
# `hl` that writes down each step.
# Usage: tests/window-minimize.sh [repo root]
#
# Changes nothing on the machine: stand-in commands only.
set -uo pipefail
root=$(realpath "${1:-.}")
for needed in jq lua; do
  command -v "$needed" >/dev/null || { echo "window-minimize: $needed is needed"; exit 2; }
done
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
pass=0 failures=0
check() { if [[ $2 == "$3" ]]; then pass=$((pass + 1)); else failures=$((failures + 1)); echo "FAIL: $1: got [$2] want [$3]"; fi; }

mkdir -p "$tmp/bin"
# Hyprland's side of `hyprctl eval`: cursor.no_warps as $NO_WARPS has it, and
# a focus that fails when $FOCUS_FAILS is set.
cat >"$tmp/hl.lua" <<'LUA'
local log = assert(io.open(os.getenv("LOG"), "a"))
local no_warps = os.getenv("NO_WARPS") == "true"
hl = {
  dsp = { focus = function(args) return args.workspace end },
  get_config = function(option)
    assert(option == "cursor.no_warps", option)
    return no_warps
  end,
  config = function(config)
    no_warps = config.cursor.no_warps
    log:write("no_warps = " .. tostring(no_warps) .. "\n")
  end,
  dispatch = function(workspace)
    log:write("focus workspace " .. workspace .. (no_warps and ", pointer kept" or ", pointer moved") .. "\n")
    if os.getenv("FOCUS_FAILS") then
      error("no such workspace")
    end
  end,
}
local ok, problem = pcall(assert(load(arg[1])))
log:close()
if not ok then
  io.stderr:write(tostring(problem) .. "\n")
  os.exit(1)
end
LUA
cat >"$tmp/bin/hyprctl" <<FAKE
#!/bin/bash
words=()
for word in "\$@"; do [[ \$word == -j ]] || words+=("\$word"); done
case \${words[0]} in
  activewindow) echo '{"address":"0xa1","workspace":{"id":3},"fullscreen":0}' ;;
  activeworkspace) echo '{"id":3,"name":"3"}' ;;
  clients) echo '[{"address":"0xa1","workspace":{"id":3},"tags":["karchy-minimized-from-7"]},{"address":"0xb2","workspace":{"id":5},"tags":[]}]' ;;
  dispatch) echo "\${words[1]}" >>"\$LOG" ;;
  eval) lua "$tmp/hl.lua" "\${words[1]}" ;;
esac
FAKE
chmod +x "$tmp/bin/hyprctl"
export PATH="$tmp/bin:$PATH" LOG=$tmp/log
unset HYPRLAND_INSTANCE_SIGNATURE NO_WARPS FOCUS_FAILS
minimize() { : >"$LOG"; "$root/bin/karchy-hyprland-window-minimize" "$@"; }

minimize
check "the active window: exit status" "$?" "0"
check "the active window: tagged, hidden, and the focus back with the pointer kept" "$(cat "$LOG")" \
  'hl.dsp.window.tag({ tag = "-karchy-minimized-from-7", window = "address:0xa1" })
hl.dsp.window.tag({ tag = "+karchy-minimized-from-3", window = "address:0xa1" })
hl.dsp.window.move({ workspace = "special:minimized", follow = false, window = "address:0xa1" })
no_warps = true
focus workspace 3, pointer kept
no_warps = false'

minimize 0xb2
check "a window by address, from another workspace: the focus stays on the one in view" "$(tail -n 4 "$LOG")" \
  'hl.dsp.window.move({ workspace = "special:minimized", follow = false, window = "address:0xb2" })
no_warps = true
focus workspace 3, pointer kept
no_warps = false'

NO_WARPS=true minimize
check "a pointer that never warps is left as it is set" "$(tail -n 1 "$LOG")" "focus workspace 3, pointer kept"

FOCUS_FAILS=1 minimize 2>/dev/null
check "a focus that fails still puts the pointer's setting back" "$(tail -n 1 "$LOG")" "no_warps = false"

echo "window-minimize: $pass passed, $failures failed"
((failures == 0))
