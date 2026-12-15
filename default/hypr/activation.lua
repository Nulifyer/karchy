-- A window that asks for focus gets it, on whatever workspace it is.
--
-- An app raises its own window through xdg-activation: `code <folder>` handing
-- the folder to the VS Code window that has it open, a link opening in a
-- browser that already runs, a notification action. misc.focus_on_activate
-- covers that only when the request carries proof of the user's input in the
-- app that made it. Hyprland 0.57.2 gives a request without that proof no
-- more than the urgent mark, and the examples above never carry it: the
-- keypress went to a terminal, a menu or a notification, not to the app that
-- raises itself. So focus follows the urgent mark as well.
--
-- Hyprland cannot tell such a request from an app that only wants attention
-- (Qt's alert(), which Telegram calls for every message). Windows tagged
-- attention-only keep the urgent mark without taking focus; the rule at the
-- end of this file tags Telegram's. A request that is not followed keeps the
-- mark too, and the bar shows it on the window's workspace.
--
-- An X11 app's modal dialog (Beyond Compare's Options, any Qt or Java app
-- under XWayland) asks for focus each time its parent gets it, and the parent
-- gets it whenever the pointer is moved onto it. Hyprland answers by putting
-- the pointer in the middle of the dialog, so the pointer could not leave it.
-- (A Wayland parent is passed over by the pointer while its dialog is open,
-- general.modal_parent_blocking; Hyprland leaves X11 out of that.) Those
-- dialogs are focused here instead, and the pointer stays where it is.
local MODAL_TAG = "x11-modal"
o.window({ modal = true, xwayland = true }, { focus_on_activate = false, tag = "+" .. MODAL_TAG })

-- Whether `window` takes the keyboard back from a window of its own app.
local function takes_back(window, active)
  return active ~= nil and active.pid == window.pid and o.window_tagged(window, MODAL_TAG)
end

hl.on("window.urgent", function(window)
  if not (window and window.mapped) or o.window_tagged(window, "attention-only") then return end

  -- The mark is set in the middle of Hyprland handling the request, and a
  -- request with proof is focused by Hyprland right after. Wait a loop, then
  -- focus only a window that is still there and still unfocused.
  local target = "address:" .. window.address
  hl.timer(function()
    local current = hl.get_window(target)
    if not (current and current.mapped) or current.active then return end

    -- Focusing a window in a closed scratchpad would open the scratchpad.
    local workspace = current.workspace
    if workspace and workspace.special and not workspace.visible then return end

    -- A menu that holds the keyboard keeps it, and so does the screensaver,
    -- which the shell draws as such a layer (D-184); the window stays urgent.
    for _, layer in ipairs(hl.get_layers() or {}) do
      if layer.mapped and layer.keyboard_interactivity == 1 then return end
    end

    -- So does a fullscreen game: losing the keyboard in the middle of a match
    -- costs more than an answer that waits. The window stays urgent.
    local active = hl.get_active_window()
    if o.fullscreen_game(active) then return end

    local pointer = takes_back(current, active) and workspace and workspace.visible and hl.get_cursor_pos()
    local before = hl.get_active_workspace()
    hl.dispatch(hl.dsp.focus({ window = target }))
    if pointer then
      hl.dispatch(hl.dsp.cursor.move({ x = pointer.x, y = pointer.y }))
    end

    -- Hyprland switches the workspace and then refuses the focus while the
    -- session is locked, and Lua cannot ask whether it is. Go back, so nothing
    -- moved behind the lock screen; the window keeps its urgent mark.
    local focused = hl.get_window(target)
    local after = hl.get_active_workspace()
    if focused and not focused.active and before and after and before.id ~= after.id then
      hl.dispatch(hl.dsp.focus({ workspace = tostring(before.id) }))
    end
  end, { timeout = 1, type = "oneshot" })
end)

-- A window something asks to bring forward without a click: the shell's
-- summon of a window that is already open (`karchy settings` with Settings
-- open). Hyprland goes to its workspace and gives it the keyboard, and
-- stacking.lua raises it. For
-- `hyprctl dispatch 'o.focus_window("address:0x...")'`.
function o.focus_window(selector)
  return function()
    local window = hl.get_window(selector)
    if not (window and window.mapped) then return end

    hl.dispatch(hl.dsp.focus({ window = selector }))
  end
end

-- Telegram asks for activation on every message it receives (upstream
-- ec305459f); it wants attention, not the keyboard.
o.window("org.telegram.desktop", { tag = "+attention-only" })
