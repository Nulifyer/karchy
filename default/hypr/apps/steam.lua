-- Steam's main window is kept open and switched to, so it is an app window: it
-- tiles on a tiling workspace and floats at this size on a floating one. Its
-- other windows (Friends List, Settings, a chat, the sign-in, its menus) float.
-- They are told apart by the title each opens with, which also keeps the float
-- rule from being recorded for every window of Steam's class.
o.window("steam", { idle_inhibit = "fullscreen" })
o.own_size_window({ class = "^steam$", title = "^Steam$", size = { 1100, 700 } })
o.window({ class = "steam", initial_title = "negative:Steam" }, { float = true })
o.window({ class = "steam", title = "Friends List" }, { size = { 460, 800 } })
