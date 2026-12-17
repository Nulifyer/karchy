-- Picture-in-picture overlays.
o.window({ title = "(Picture.?in.?[Pp]icture)" }, { tag = "+pip" })
o.window({ tag = "pip" }, {
  float = true,
  pin = true,
  size = { 600, 338 },
  keep_aspect_ratio = true,
  border_size = 0,
  move = { "(monitor_w-window_w-40)", "(monitor_h*0.04)" },
})

-- Google Meet PiP uses the meeting title instead of "Picture-in-Picture". A
-- browser window showing the meeting has that title too, with the browser's
-- name after it, and is left as it opens.
o.window({
  tag = "chromium-based-browser",
  title = "^Meet - .+",
  initial_title = "negative:.* - (Brave|Google Chrome|Chromium|Microsoft.*Edge|Vivaldi|Helium).*",
}, {
  float = true,
  pin = true,
  size = { 600, 338 },
  keep_aspect_ratio = true,
  border_size = 0,
  move = { "(monitor_w-window_w-40)", "(monitor_h-window_h-40)" },
})
