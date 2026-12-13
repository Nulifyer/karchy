pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import "BorderGeometry.js" as Geometry

// Color surfaces for the shell. Foundational palette (foreground, background,
// accent, urgent) comes from theme/colors.toml. Per-surface roles come from
// theme/shell.toml — generated per theme from default/themed/shell.toml.tpl,
// or shipped directly by a theme to replace the generated file. Surfaces that
// don't appear in shell.toml fall back to the foundational palette.
//
// Derived roles (docs/architecture.md, "Shell design foundations"): quieter
// text (`secondaryText`, `disabledText`), the keyboard `focus` ring color and
// the `status` colors are computed from the palette, so every theme gets them
// with a contrast floor and nothing per theme to maintain.
QtObject {
  id: root

  readonly property string home: Quickshell.env("HOME")
  readonly property string stateHome: home + "/.local/state"
  // KARCHY_THEME_DIR names a theme folder outright: the sign-in screen runs
  // before anyone has a theme of their own and wears the default one.
  readonly property string currentThemePath: Quickshell.env("KARCHY_THEME_DIR") || (stateHome + "/karchy/current/theme")

  property color foreground: "#cacccc"
  property color background: "#101315"
  property color accent: "#cacccc"
  property color urgent: "#a55555"
  property color muted: "#707880"
  // Every `name = "#rrggbb"` in colors.toml, for roles that look past the
  // fixed keys above (the status colors search red, yellow, green and their
  // bright and ANSI variants).
  property var paletteValues: ({})

  // ---------------------------------------------------------- floors
  //
  // WCAG asks 4.5:1 of text and 3:1 of what shows a control or its state.
  // The floors sit a little above, so a color still clears them once the
  // screen rounds it to 8 bits a channel.
  readonly property real textContrast: 4.55
  readonly property real graphicContrast: 3.05

  // The strongest state fill a row or field paints under its text: the
  // selected, hover and focus fills of [controls], text color over the
  // surface. Text roles clear their floor on it as well as on the bare
  // surface, so a description stays readable in a selected row and a
  // placeholder in a focused field.
  readonly property real stateFillAlpha: Math.max(
    pickAlpha("controls.selected-fill-alpha", 0.18),
    pickAlpha("controls.hover-cursor-fill-alpha", 0.12),
    pickAlpha("controls.focus-fill-alpha", 0.12))
  function stateFill(text, surface) {
    return Util.mix(text, surface, root.stateFillAlpha)
  }
  // A pane's tint over the background (Style.opacity.faint): a window's
  // sidebar, where a selected row's state fill lies over it.
  readonly property real paneTintAlpha: 0.04

  // ---------------------------------------------------------- text roles
  //
  // Quieter text blends the text color toward the surface it sits on, so it
  // fades the same way in dark and light themes (Qt.darker() only fades a
  // light color; on a light theme's dark text it adds contrast instead).
  // The blend then backs off toward the text color until it clears its floor.

  // `c` moved toward `toward` just far enough to reach `ratio` on `surface`;
  // `toward` itself when even that falls short.
  function ensureContrastToward(c, toward, surface, ratio) {
    if (Util.contrast(c, surface) >= ratio) return c
    if (Util.contrast(toward, surface) < ratio) return toward
    var lo = 0, hi = 1
    for (var i = 0; i < 12; i++) {
      var m = (lo + hi) / 2
      if (Util.contrast(Util.mix(toward, c, m), surface) >= ratio) hi = m
      else lo = m
    }
    return Util.mix(toward, c, hi)
  }

  // Secondary text: descriptions, metadata, section headers, placeholders,
  // a dimmed icon that still says something. Readable body text, at least
  // 4.5:1 on its surface and on the state fills drawn over it (or the text
  // color itself when the theme's own text has less), and quieter than `text`.
  function secondaryText(text, surface) {
    var fg = text === undefined ? root.foreground : text
    var bg = surface === undefined ? root.background : surface
    return ensureContrastToward(Util.mix(fg, bg, 0.72), fg, root.stateFill(fg, bg), root.textContrast)
  }

  // Disabled or out-of-scope content: a control that can't be used now, a day
  // outside the shown month. Visibly present (2:1 floor) but not meant to be
  // read as active content.
  function disabledText(text, surface) {
    var fg = text === undefined ? root.foreground : text
    var bg = surface === undefined ? root.background : surface
    return ensureContrastToward(Util.mix(fg, bg, 0.45), fg, bg, 2.0)
  }

  // The opacity at which `c` drawn over `surface` reaches `ratio` on it:
  // `least` where that is already enough, and also where even the solid
  // color falls short (it is then drawn on some other surface than this). A control's border is the text color at a theme's opacity; this is
  // its floor, so the outline of a button or a field reads in every theme
  // (WCAG asks 3:1 of what shows where a control is).
  function alphaForContrast(c, surface, ratio, least) {
    if (Util.contrast(Util.mix(c, surface, least), surface) >= ratio) return least
    if (Util.contrast(c, surface) < ratio) return least
    var lo = least, hi = 1
    for (var i = 0; i < 10; i++) {
      var m = (lo + hi) / 2
      if (Util.contrast(Util.mix(c, surface, m), surface) >= ratio) hi = m
      else lo = m
    }
    return hi
  }

  // On the theme's own text and background, which every surface uses unless
  // its shell.toml section overrides them.
  readonly property color textSecondary: secondaryText(foreground, background)
  readonly property color textDisabled: disabledText(foreground, background)

  // `c` with its HSL lightness pushed away from `surfaces` (lighter on a dark
  // first surface, darker on a light one) until it reaches `ratio` on every
  // one of them. Hue and saturation stay, so a red stays a red.
  function ensureContrastLightness(c, surfaces, ratio) {
    function worst(x) {
      var w = 21
      for (var i = 0; i < surfaces.length; i++) w = Math.min(w, Util.contrast(x, surfaces[i]))
      return w
    }
    if (worst(c) >= ratio) return c
    var h = Math.max(0, c.hslHue), s = c.hslSaturation, l = c.hslLightness
    var up = Util.luminance(surfaces[0]) < 0.18
    var lo = up ? l : 0, hi = up ? 1 : l
    var end = Qt.hsla(h, s, up ? hi : lo, 1)
    if (worst(end) < ratio) return end
    for (var j = 0; j < 14; j++) {
      var m = (lo + hi) / 2
      var ok = worst(Qt.hsla(h, s, m, 1)) >= ratio
      if (up === ok) hi = m
      else lo = m
    }
    return Qt.hsla(h, s, up ? hi : lo, 1)
  }

  // The keyboard focus ring (and the panel/menu keyboard cursor): the theme's
  // accent, kept at 3:1 against the background and against the selected fill
  // it may surround, so it reads as a ring in every theme.
  readonly property color focus: ensureContrastLightness(accent,
    [background, stateFill(foreground, background)], graphicContrast)

  // The accent as a mark that shows a state: a checked box's fill, the bar
  // beside a selected row. Held to 3:1 on the background and the state fill,
  // like the focus ring; drawn apart from the ring (the ring sits outside a
  // checked box) so the two never merge.
  readonly property color accentMark: focus
  // What is drawn on an accentMark fill: the check in a checked box.
  readonly property color accentMarkText: Util.contrast(background, accentMark) >= Util.contrast(foreground, accentMark)
    ? background : foreground

  // `c` with its HSL lightness moved away from `text` until `text` reads at
  // `ratio` on `c` and on `c` mixed `toward` text by `mixed` (a hover or
  // pressed shade of the same fill).
  function fillForText(c, text, ratio, mixed) {
    function worst(x) {
      return Math.min(Util.contrast(text, x), Util.contrast(text, Util.mix(text, x, mixed)))
    }
    if (worst(c) >= ratio) return c
    var h = Math.max(0, c.hslHue), s = c.hslSaturation, l = c.hslLightness
    var up = Util.luminance(text) < 0.18
    var lo = up ? l : 0, hi = up ? 1 : l
    for (var j = 0; j < 14; j++) {
      var m = (lo + hi) / 2
      var ok = worst(Qt.hsla(h, s, m, 1)) >= ratio
      if (up === ok) hi = m
      else lo = m
    }
    return Qt.hsla(h, s, up ? hi : lo, 1)
  }

  // Text on a solid accent fill (a primary button): whichever of the theme's
  // background and foreground stands out more on the accent.
  //
  // Not named onAccent: QML reads a binding to a name that starts with "on"
  // and a capital as a signal handler, so that property stayed the invalid
  // color (black) in every theme, 2.9:1 on a light theme's dark accent.
  readonly property color accentText: Util.contrast(background, accent) >= Util.contrast(foreground, accent)
    ? background : foreground
  // A primary button's fill: the accent, made lighter or darker where needed
  // so `accentText` reads on it at 4.5:1, pressed (a fifth toward the text)
  // included.
  readonly property color accentFill: fillForText(accent, accentText, textContrast, 0.2)

  function asColor(v) { return typeof v === "string" ? Qt.color(v) : v }

  // The accent as text on the background and on a hovered or selected row
  // (the menu's cursor row, a link-like hint).
  function accentAsText(c, surface, text) {
    var bg = surface === undefined ? root.background : surface
    var fg = text === undefined ? root.foreground : text
    return ensureContrastLightness(c, [bg, root.stateFill(fg, bg)], root.textContrast)
  }

  // ---------------------------------------------------------- status roles
  //
  // error / warning / success start from the theme's red / yellow / green.
  // A theme's slot doesn't always hold that hue (lumon's red is blue,
  // matte-black's yellow is red, the mono themes are grey), and a status
  // color must mean the same thing in every theme, so the first candidate
  // whose hue fits wins, then karchy's default theme's color. A theme can pin
  // one in shell.toml `[status]`. Each is then kept at 4.5:1 on the
  // background, so it works as text, as an icon and as a border; text drawn
  // on a solid status fill uses the paired `*Text` color. The floor counts
  // the state fills too, on the background and on a pane's tint: a VM's or
  // a container's state in a selected sidebar row.
  readonly property var statusHues: ({
    error: { ranges: [[340, 360], [0, 25]], keys: ["red", "bright_red", "color1", "color9"], fallback: "#ea6962" },
    warning: { ranges: [[25, 62]], keys: ["yellow", "bright_yellow", "orange", "color3", "color11"], fallback: "#d8a657" },
    success: { ranges: [[62, 175]], keys: ["green", "bright_green", "color2", "color10"], fallback: "#a9b665" }
  })

  function hueFits(c, ranges) {
    if (c.hsvHue < 0 || c.hsvSaturation < 0.25 || c.hsvValue < 0.2) return false
    var deg = c.hsvHue * 360
    for (var i = 0; i < ranges.length; i++)
      if (deg >= ranges[i][0] && deg < ranges[i][1]) return true
    return false
  }

  function statusColor(role) {
    var spec = statusHues[role]
    var base = null
    var pinned = shellValues["status." + role]
    if (typeof pinned === "string" && pinned.length > 0 && !statusHues[pinned.toLowerCase()]) {
      var resolved = flatColor(pinned, null)
      if (resolved) base = Qt.color(resolved)
    }
    for (var i = 0; !base && i < spec.keys.length; i++) {
      var hex = paletteValues[spec.keys[i]]
      if (hex && hueFits(Qt.color(hex), spec.ranges)) base = Qt.color(hex)
    }
    if (!base) base = Qt.color(spec.fallback)
    return ensureContrastLightness(base, [background, stateFill(foreground, background),
      stateFill(foreground, Util.mix(foreground, background, paneTintAlpha))], textContrast)
  }

  readonly property QtObject status: QtObject {
    readonly property color error: root.statusColor("error")
    readonly property color warning: root.statusColor("warning")
    readonly property color success: root.statusColor("success")
    // Each status color clears 4.5:1 on the background (and on a selected
    // row), so the background reads on a solid status fill just as well.
    readonly property color errorText: root.background
    readonly property color warningText: root.background
    readonly property color successText: root.background
  }

  // ---------------------------------------------------------- device colors
  //
  // Task manager draws each kind of device in its own color, so a graph is
  // told apart at a glance: CPU blue, memory purple, disk green, network
  // orange, GPU cyan; fans take the focus color. Each starts from the
  // theme's palette slot when its hue fits (a theme's blue may lean teal)
  // and stands 25 degrees of hue from the kinds before it, else the first
  // of karchy's own colors that does, else the hue farthest from theirs;
  // then it is kept at 3:1 on the background. A device's second line (disk write, network upload) is its
  // color moved halfway to the text color.
  readonly property var deviceHues: [
    { kind: "cpu", ranges: [[150, 260]], keys: ["blue", "bright_blue", "color4", "color12"], fallbacks: ["#6d9fd8"] },
    { kind: "memory", ranges: [[255, 350]], keys: ["magenta", "purple", "bright_magenta", "color5", "color13"],
      fallbacks: ["#b48ead", "#d3869b"] },
    { kind: "disk", ranges: [[62, 150]], keys: ["green", "bright_green", "color2", "color10"], fallbacks: ["#a9b665", "#89b482"] },
    { kind: "net", ranges: [[15, 62]], keys: ["orange", "yellow", "bright_yellow", "color3", "color11"],
      fallbacks: ["#e1875c", "#d8a657"] },
    { kind: "gpu", ranges: [[150, 215]], keys: ["cyan", "bright_cyan", "color6", "color14"],
      fallbacks: ["#7fc8c2", "#6d9fd8", "#d8a657"] }
  ]

  readonly property var device: {
    var out = { fans: focus }
    var hues = []
    function apart(c) {
      for (var j = 0; j < hues.length; j++) {
        var d = Math.abs(c.hsvHue * 360 - hues[j])
        if (Math.min(d, 360 - d) < 25) return false
      }
      return true
    }
    for (var i = 0; i < deviceHues.length; i++) {
      var spec = deviceHues[i]
      var base = null
      for (var k = 0; !base && k < spec.keys.length; k++) {
        var hex = paletteValues[spec.keys[k]]
        if (hex && hueFits(Qt.color(hex), spec.ranges) && apart(Qt.color(hex))) base = Qt.color(hex)
      }
      for (var f = 0; !base && f < spec.fallbacks.length; f++)
        if (apart(Qt.color(spec.fallbacks[f]))) base = Qt.color(spec.fallbacks[f])
      if (!base) {
        var best = 0, far = -1
        for (var h = 0; h < 360; h += 5) {
          var near = 360
          for (var n = 0; n < hues.length; n++) near = Math.min(near, Math.abs(h - hues[n]), 360 - Math.abs(h - hues[n]))
          if (near > far) { far = near; best = h }
        }
        base = Qt.hsva(best / 360, 0.45, 0.82, 1)
      }
      hues.push(base.hsvHue * 360)
      out[spec.kind] = ensureContrastLightness(base, [background], graphicContrast)
    }
    return out
  }

  function deviceColor(kind) { return device[kind] || focus }

  function deviceColor2(kind) {
    return ensureContrastLightness(Util.mix(deviceColor(kind), foreground, 0.5), [background], graphicContrast)
  }

  // Flat dictionary of "section.key" -> raw string from shell.toml.
  // Reassigning this whole property is what makes surface bindings below
  // re-evaluate when the theme swaps; mutating it in place would not.
  property var shellValues: ({})

  function pick(key, fallback) {
    var v = shellValues[key]
    return (typeof v === "string" && v.length > 0) ? v : fallback
  }

  function pickAlpha(key, fallback) {
    var v = shellValues[key]
    if (typeof v !== "string" || v.length === 0) return fallback
    var n = Number(v)
    if (!isFinite(n)) return fallback
    return Util.clampAlpha(n)
  }

  function firstColorToken(value) {
    var parts = String(value || "").replace(/^\s+|\s+$/g, "").split(/\s+/)
    for (var i = 0; i < parts.length; i++) {
      if (!parts[i].match(/^-?\d+(?:\.\d+)?deg$/)) return parts[i]
    }
    return value
  }

  function flatColor(value, fallback) {
    var seen = Object.create(null)
    var token = firstColorToken(value)
    var role = String(token || "").replace(/^\s+|\s+$/g, "").toLowerCase()
    while (root.shellValues[role] && root.shellValues[role] !== token) {
      if (seen[role]) return fallback
      seen[role] = true
      token = firstColorToken(root.shellValues[role])
      role = String(token || "").replace(/^\s+|\s+$/g, "").toLowerCase()
    }
    if (role === "foreground" || role === "text") return root.foreground
    if (role === "accent") return root.accent
    if (role === "urgent") return root.urgent
    if (role === "muted") return root.muted
    if (role === "background") return root.background
    if (role === "focus") return root.focus
    if (role === "error" || role === "warning" || role === "success") return root.status[role]
    if (role === "transparent") return Qt.rgba(0, 0, 0, 0)

    var color = Geometry.canonicalColor(token, 1)
    if (typeof color === "string" && color === token && token.charAt(0) !== "#") return fallback
    return color
  }

  // Compose a color from a base-color key and its `-alpha` companion. If the
  // base token is a gradient, color-only consumers use the first stop.
  function composed(colorKey, alphaKey, colorFallback, alphaFallback) {
    return Util.alpha(flatColor(pick(colorKey, colorFallback), colorFallback), pickAlpha(alphaKey, alphaFallback))
  }

  readonly property QtObject bar: QtObject {
    property color background: root.composed("bar.background", "bar.background-alpha", root.background, 1.0)
    property color text: root.pick("bar.text", root.foreground)
    property color active: root.pick("bar.active", root.urgent)
  }
  readonly property QtObject popups: QtObject {
    property color background: root.composed("popups.background", "popups.background-alpha", root.background, 1.0)
    property color text: root.pick("popups.text", root.foreground)
    property color border: root.composed("popups.border", "popups.border-alpha", root.accent, 1.0)
  }
  readonly property QtObject tooltip: QtObject {
    property color background: root.composed("tooltip.background", "tooltip.background-alpha", root.background, 1.0)
    property color text: root.pick("tooltip.text", root.foreground)
    property color border: root.composed("tooltip.border", "tooltip.border-alpha", root.foreground, 1.0)
  }
  readonly property QtObject notifications: QtObject {
    property color background: root.composed("notifications.background", "notifications.background-alpha", root.background, 1.0)
    property color text: root.pick("notifications.text", root.foreground)
    property color border: root.composed("notifications.border", "notifications.border-alpha", root.accent, 1.0)
    property color countdown: root.pick("notifications.countdown", root.accent)
  }
  readonly property QtObject menu: QtObject {
    property color background: root.composed("menu.background", "menu.background-alpha", root.background, 1.0)
    property color text: root.pick("menu.text", root.foreground)
    property color border: root.composed("menu.border", "menu.border-alpha", root.foreground, 1.0)
    property color scrim: root.composed("menu.scrim", "menu.scrim-alpha", root.background, 0.5)
    property color selectedBackground: root.composed("menu.selected-background", "menu.selected-background-alpha", root.foreground, 0.08)
    // A theme's own color is kept, with the contrast floor the accent gets.
    property color selectedText: root.accentAsText(root.asColor(root.flatColor(root.pick("menu.selected-text", "accent"), root.accent)),
      background, text)
    property color selectedBorder: root.composed("menu.selected-border", "menu.selected-border-alpha", root.foreground, 0.0)
  }
  // An overlay with no card of its own (the speed test, a Wi-Fi code)
  // darkens the whole screen to a fixed near-black, whatever the theme, so
  // what stands on it has a fixed light palette and not the themed text. A
  // code people scan is dark on white for the same reason.
  readonly property QtObject deepScrim: QtObject {
    readonly property color background: Qt.rgba(0, 0, 0, 0.78)
    readonly property color text: "white"
    readonly property color textDim: Qt.rgba(1, 1, 1, 0.55)
    readonly property color urgent: "#ff6b6b"
    readonly property color codeInk: "#111111"
    readonly property color codePaper: "white"
  }
  // polkit + lock share a single border-alpha across border / border-active /
  // border-error: the three states are mutually exclusive in time, so one
  // companion is enough.
  readonly property QtObject polkit: QtObject {
    property color background: root.composed("polkit.background", "polkit.background-alpha", root.background, 1.0)
    property color text: root.pick("polkit.text", root.foreground)
    property color textError: root.flatColor(root.pick("polkit.text-error", "error"), root.status.error)
    property color border: root.composed("polkit.border", "polkit.border-alpha", root.accent, 1.0)
    property color borderError: root.composed("polkit.border-error", "polkit.border-alpha", root.status.error, 1.0)
    property color accent: root.pick("polkit.accent", root.accent)
    property color scrim: root.composed("polkit.scrim", "polkit.scrim-alpha", root.background, 0.5)
  }
  // The lock's field stands over the blurred wallpaper, which can be
  // anything from white to black. Its background is the theme's, made only
  // as much more opaque as it takes for the text to read at 4.5:1 over
  // either, and the placeholder and the error are held to 4.5:1 on both.
  // A little over textContrast: the field is two colors rounded, not one.
  readonly property real lockContrast: textContrast + 0.1
  function solid(c) { c = asColor(c); return Qt.rgba(c.r, c.g, c.b, 1) }
  function fieldAlpha(text, base, least) {
    function worst(a) {
      return Math.min(Util.contrast(text, Util.mix(base, "white", a)), Util.contrast(text, Util.mix(base, "black", a)))
    }
    if (worst(least) >= lockContrast) return least
    if (worst(1) < lockContrast) return 1
    var lo = least, hi = 1
    for (var i = 0; i < 10; i++) {
      var m = (lo + hi) / 2
      if (worst(m) >= lockContrast) hi = m
      else lo = m
    }
    return hi
  }

  readonly property QtObject lock: QtObject {
    readonly property color _base: root.composed("lock.background", "lock.background-alpha", root.background, 0.8)
    readonly property color _solid: root.solid(_base)
    readonly property real _alpha: root.fieldAlpha(root.solid(text), _solid, _base.a)
    readonly property color _overLight: Util.mix(_solid, "white", _alpha)
    readonly property color _overDark: Util.mix(_solid, "black", _alpha)
    readonly property color _placeholder: root.shellValues["lock.placeholder"]
      ? root.flatColor(root.shellValues["lock.placeholder"], Util.mix(root.foreground, root.background, 0.66))
      : Util.mix(root.foreground, root.background, 0.66)
    property color background: Util.alpha(_solid, _alpha)
    property color text: root.pick("lock.text", root.foreground)
    property color placeholder: root.ensureContrastToward(
      root.ensureContrastToward(root.solid(_placeholder), root.solid(text), _overLight, root.lockContrast),
      root.solid(text), _overDark, root.lockContrast)
    property color textError: root.ensureContrastLightness(
      root.asColor(root.flatColor(root.pick("lock.text-error", "error"), root.status.error)),
      [_overLight, _overDark], root.lockContrast)
    property color border: root.composed("lock.border", "lock.border-alpha", root.foreground, 1.0)
    property color borderActive: root.composed("lock.border-active", "lock.border-alpha", root.accent, 1.0)
    property color borderError: root.composed("lock.border-error", "lock.border-alpha", root.status.error, 1.0)
    property color selection: root.composed("lock.selection", "lock.selection-alpha", root.accent, 0.45)
  }
  // The image picker has no card surface or backdrop; per-slice dim
  // overlays / text outlines use the foundational `background` color directly.
  readonly property QtObject imagePicker: QtObject {
    property color text: root.pick("image-picker.text", root.foreground)
    property color selectedBorder: root.composed("image-picker.selected-border", "image-picker.selected-border-alpha", root.accent, 1.0)
    property color unselectedBorder: root.composed("image-picker.unselected-border", "image-picker.unselected-border-alpha", root.foreground, 0.28)
  }

  function loadColors(raw) {
    var lines = String(raw || "").split("\n")
    var foundAccent = false
    var foundMuted = false
    var loadedForeground = false
    var loadedBackground = false
    var color0Value = ""
    var color4Value = ""
    var color7Value = ""
    var color8Value = ""
    var nextPalette = {}
    for (var i = 0; i < lines.length; i++) {
      var match = lines[i].match(/^\s*([A-Za-z0-9_-]+)\s*=\s*["']?(#[0-9A-Fa-f]{6})/)
      if (!match) continue
      if (nextPalette[match[1]] === undefined) nextPalette[match[1]] = match[2]
      if (match[1] === "foreground") { foreground = match[2]; loadedForeground = true }
      else if (match[1] === "background") { background = match[2]; loadedBackground = true }
      // Prefer the explicit `accent` key; only fall back to color4 when the
      // theme doesn't define a separate accent. color4 appears later in the
      // file so the old single-property approach clobbered accent with it.
      else if (match[1] === "accent") { accent = match[2]; foundAccent = true }
      else if (match[1] === "muted") { muted = match[2]; foundMuted = true }
      else if (match[1] === "color0") color0Value = match[2]
      else if (match[1] === "color4") color4Value = match[2]
      else if (match[1] === "color7") color7Value = match[2]
      else if (match[1] === "color8") color8Value = match[2]
      else if (match[1] === "red" || match[1] === "color1") urgent = match[2]
    }
    if (!loadedBackground && color0Value.length > 0) background = color0Value
    if (!loadedForeground && color7Value.length > 0) foreground = color7Value
    if (!foundAccent && color4Value.length > 0) accent = color4Value
    if (!foundMuted) muted = color8Value.length > 0 ? color8Value : foreground
    paletteValues = nextPalette
  }

  // Last theme-supplied and user-supplied shell.toml dicts, kept separate so
  // either can be reloaded without re-reading the other. `shellValues` is
  // always the merge of theme (base) and user (override) — see mergeShell.
  property var themeShellValues: ({})
  property var userShellValues: ({})

  // Single TOML walker for shell.toml. Both Color (surface roles) and Style
  // (typography, spacing, bar, control states) consume the resulting dict.
  // Accepts quoted strings, bare numeric values, bare width lists, and bare
  // role names; tolerates inline comments. Numbers are kept as strings here —
  // readers coerce when they pull a value.
  function parseShell(raw) {
    var parsed = {}
    var text = String(raw || "")
    if (text) {
      var lines = text.split("\n")
      var section = ""
      for (var i = 0; i < lines.length; i++) {
        var line = lines[i].replace(/^\s+|\s+$/g, "")
        if (!line || line.charAt(0) === "#") continue
        var sectionMatch = line.match(/^\[([A-Za-z0-9_-]+)\]\s*(#.*)?$/)
        if (sectionMatch) { section = sectionMatch[1]; continue }
        var stringKv = line.match(/^([A-Za-z0-9_-]+)\s*=\s*["']([^"']+)["']\s*(#.*)?$/)
        var numKv = line.match(/^([A-Za-z0-9_-]+)\s*=\s*(-?\d+(?:\.\d+)?)\s*(#.*)?$/)
        var widthKv = line.match(/^([A-Za-z0-9_-]+)\s*=\s*(-?\d+(?:\.\d+)?(?:\s+-?\d+(?:\.\d+)?){1,3})\s*(#.*)?$/)
        var bareKv = line.match(/^([A-Za-z0-9_-]+)\s*=\s*([A-Za-z][A-Za-z0-9_-]*)\s*(#.*)?$/)
        var kv = stringKv || numKv || widthKv || bareKv
        if (!kv || !section) continue
        parsed[section + "." + kv[1]] = kv[2]
      }
    }
    return parsed
  }

  // Re-derive `shellValues` from theme base + user override and push it to
  // Style. User keys win, so a machine-level `~/.config/karchy/shell.toml`
  // survives theme switches (which replace only themeShellValues).
  function mergeShell() {
    var merged = {}
    for (var tk in themeShellValues) merged[tk] = themeShellValues[tk]
    for (var uk in userShellValues) merged[uk] = userShellValues[uk]
    shellValues = merged
    Style.applyShellValues(merged)
  }

  function loadShell(raw) {
    themeShellValues = parseShell(raw)
    mergeShell()
  }

  function loadUserShell(raw) {
    userShellValues = parseShell(raw)
    mergeShell()
  }

  // Startup load only. Runtime theme switches push the payload explicitly
  // through shell IPC.
  property FileView colorsFile: FileView {
    id: colorsFile
    path: root.currentThemePath + "/colors.toml"
    watchChanges: false
    printErrors: false
    onLoaded: root.loadColors(text())
  }
  property FileView shellFile: FileView {
    id: shellFile
    path: root.currentThemePath + "/shell.toml"
    watchChanges: false
    printErrors: false
    onLoaded: root.loadShell(text())
    onLoadFailed: root.loadShell("")
  }
  // Machine-level override, layered on top of whatever theme is active. This
  // is where `karchy display text size` writes `[font] base-size`. Watched so the
  // CLI takes effect live without restarting the shell; absent by default.
  property FileView userShellFile: FileView {
    id: userShellFile
    path: root.home + "/.config/karchy/shell.toml"
    watchChanges: true
    printErrors: false
    onLoaded: root.loadUserShell(text())
    // Re-read on change (including first creation) before loading — `text()`
    // is stale in the change signal itself, so route both paths through reload
    // → onLoaded to always parse fresh content.
    onFileChanged: reload()
    onLoadFailed: root.loadUserShell("")
  }
}
