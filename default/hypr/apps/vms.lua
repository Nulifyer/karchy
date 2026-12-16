-- The Virtual machines, Containers, Agent screens and Task manager windows are
-- shell windows (the shell's class), matched by title as Settings is. App
-- windows that give themselves a size (D-175, system.lua): tiles on a tiling
-- workspace, floating at their own size on a floating one.
o.own_size_window({ class = "^karchy-shell$", title = "^Virtual machines$", size = { 960, 680 } })
o.own_size_window({ class = "^karchy-shell$", title = "^Containers$", size = { 1000, 680 } })
o.own_size_window({ class = "^karchy-shell$", title = "^Agent screens$", size = { 960, 584 } })
o.own_size_window({ class = "^karchy-shell$", title = "^Task manager$", size = { 1040, 640 } })
