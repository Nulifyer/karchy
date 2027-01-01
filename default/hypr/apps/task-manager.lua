-- Task manager's summary view (SummaryWindow.qml): a small window above the
-- others on every workspace, as picture-in-picture is, whichever way the
-- workspace arranges its windows. It opens without taking the keyboard, and
-- has no titlebar (workspace-modes.lua).
-- Matched by the title it opens with, so the rule is its own and not one for
-- every window of the shell's class (o.window).
local CLASS, TITLE = "^karchy-shell$", "^Task manager summary$"

o.window({ class = CLASS, initial_title = TITLE }, {
  float = true,
  pin = true,
  no_initial_focus = true,
  size = { 260, 236 },
  move = { "(monitor_w-window_w-40)", "(monitor_h-window_h-40)" },
})

-- Where it opens next, from the top left of the monitor in use, and how large:
-- the window says so before it opens, so it is never seen anywhere else
-- first. Without a size Hyprland gives it the tile it would have had.
function o.task_manager_summary_opens_at(x, y, width, height)
  hl.window_rule({
    name = "karchy-task-manager-summary-place",
    enabled = true,
    match = { class = CLASS, initial_title = TITLE },
    move = { x, y },
    size = { width, height },
  })
end
