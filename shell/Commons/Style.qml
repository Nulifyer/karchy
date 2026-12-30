pragma Singleton
import QtQuick
import qs.Commons as Commons
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io

// Shared structural style tokens for the shell. Color is the palette
// singleton; Style holds everything else themes can influence — corner
// rounding, gap to screen edges, state affordances, spacing, typography
// scale, and bar dimensions.
//
// `cornerRadius` mirrors Hyprland's `decoration:rounding`. `gapsOut` is
// half of Hyprland's `general:gaps_out` — Hyprland's value works well as
// a window-to-window gap but feels too cavernous when used as the
// distance from a panel/notification to the screen edge, so the shell
// halves it. Themes and user Hyprland config own those values; the
// shell picks them up by re-running `hyprctl getoption` on startup and
// after theme IPC applies a theme.
//
// Typography, spacing, and bar size come from theme/shell.toml.
// `[font] base-size` is the rem root; every `Style.font.<token>` derives
// from it via the scale multipliers below unless the theme pins that
// specific token. `[spacing] scale` multiplies shared margins, gaps,
// padding, controls, and panel dimensions while preserving each component's
// proportions; by default it also tracks `base-size`. `[bar]
// size-horizontal` / `size-vertical` set the cross-axis dimension for
// top/bottom and left/right bars at the default 12px font size; by default
// those dimensions scale with `base-size` so larger fonts don't clip.
QtObject {
  id: root

  property int cornerRadius: 0
  property int gapsOut: 5

  // ---------------------------------------------------------- state tokens
  //
  // Shared interactive-state tokens for every reusable surface in the kit.
  // The vocabulary:
  //   normal       — idle control chrome
  //   hover-cursor — mouse hover OR panel keyboard cursor (`hasCursor`)
  //   selected     — persistent chosen/current state
  //   focus        — actual Qt activeFocus, and the keyboard cursor of the
  //                  panels and the menu: the hover-cursor fill plus a ring
  //                  (FocusRing, Border.focusSpec) in Commons.Color.focus
  //
  // Each state has a color token plus fill/border alphas. Color tokens
  // may be palette roles (`foreground`, `accent`, `urgent`, `background`)
  // or hex colors. Set a state's border width to 0 to drop that border.
  property var styleOverrides: ({})

  function styleRawNum(key) {
    var v = styleOverrides[key]
    var n = Number(v)
    return isFinite(n) ? n : null
  }

  function styleNum(key, fallback) {
    var n = styleRawNum(key)
    return n === null ? fallback : n
  }

  function styleAlpha(key, fallback) {
    return Util.clampAlpha(styleNum(key, fallback))
  }

  function styleString(key, fallback) {
    var v = styleOverrides[key]
    if (typeof v !== "string") return fallback
    v = v.replace(/^\s+|\s+$/g, "")
    return v.length > 0 ? v : fallback
  }

  readonly property string normalColorToken: styleString("normal-color", "foreground")
  readonly property string hoverColorToken: styleString("hover-cursor-color", "foreground")
  readonly property string selectedColorToken: styleString("selected-color", "foreground")
  readonly property string pressedColorToken: styleString("pressed-color", hoverColorToken)
  readonly property string focusColorToken: styleString("focus-color", hoverColorToken)
  readonly property string selectionColorToken: styleString("selection-color", "foreground")

  readonly property int normalBorderWidth: Math.max(0, Math.round(styleNum("normal-border-width", 1)))
  readonly property int hoverBorderWidth: Math.max(0, Math.round(styleNum("hover-cursor-border-width", normalBorderWidth)))
  readonly property int selectedBorderWidth: Math.max(0, Math.round(styleNum("selected-border-width", 0)))
  // The focus ring: two pixels at the default text size, growing with it.
  readonly property int focusBorderWidth: Math.max(0, Math.round(styleNum("focus-border-width", Math.max(1, space(2)))))

  readonly property real normalFillAlpha:    styleAlpha("normal-fill-alpha", 0.04)
  readonly property real hoverFillAlpha:     styleAlpha("hover-cursor-fill-alpha", 0.12)
  readonly property real selectedFillAlpha:  styleAlpha("selected-fill-alpha", 0.18)
  readonly property real pressedFillAlpha:   styleAlpha("pressed-fill-alpha", 0.22)
  readonly property real focusFillAlpha:     styleAlpha("focus-fill-alpha", hoverFillAlpha)
  readonly property real selectionFillAlpha: styleAlpha("selection-fill-alpha", 0.35)

  readonly property real normalBorderAlpha:   styleAlpha("normal-border-alpha", 0.4)
  readonly property real hoverBorderAlpha:    styleAlpha("hover-cursor-border-alpha", 0.4)
  readonly property real selectedBorderAlpha: styleAlpha("selected-border-alpha", 1.0)
  readonly property real focusBorderAlpha:    styleAlpha("focus-border-alpha", 1.0)

  function colorFromHex(value, fallback) {
    var s = String(value || "").replace(/^\s+|\s+$/g, "")
    var shortHex = s.match(/^#([0-9A-Fa-f]{3})$/)
    if (shortHex) {
      var sh = shortHex[1]
      return Qt.rgba(
        parseInt(sh.charAt(0) + sh.charAt(0), 16) / 255,
        parseInt(sh.charAt(1) + sh.charAt(1), 16) / 255,
        parseInt(sh.charAt(2) + sh.charAt(2), 16) / 255,
        1)
    }
    var hex = s.match(/^#([0-9A-Fa-f]{6})([0-9A-Fa-f]{2})?$/)
    if (!hex) return fallback
    var h = hex[1]
    return Qt.rgba(
      parseInt(h.substr(0, 2), 16) / 255,
      parseInt(h.substr(2, 2), 16) / 255,
      parseInt(h.substr(4, 2), 16) / 255,
      hex[2] ? parseInt(hex[2], 16) / 255 : 1)
  }

  function resolveStateColor(token, foreground, accent, urgent, fallback) {
    var fb = fallback || foreground || Commons.Color.foreground
    var s = String(token || "").replace(/^\s+|\s+$/g, "")
    var role = s.toLowerCase()
    if (role === "foreground" || role === "text") return foreground || Commons.Color.foreground
    if (role === "accent") return accent || Commons.Color.accent
    if (role === "urgent") return urgent || Commons.Color.urgent
    if (role === "background") return Commons.Color.background
    if (role === "transparent") return Qt.rgba(0, 0, 0, 0)
    return colorFromHex(s, fb)
  }

  function normalStateColor(foreground, accent, urgent) {
    return resolveStateColor(normalColorToken, foreground, accent, urgent, foreground || Commons.Color.foreground)
  }

  function hoverStateColor(foreground, accent, urgent) {
    return resolveStateColor(hoverColorToken, foreground, accent, urgent, foreground || Commons.Color.foreground)
  }

  function selectedStateColor(foreground, accent, urgent) {
    return resolveStateColor(selectedColorToken, foreground, accent, urgent, foreground || Commons.Color.foreground)
  }

  function pressedStateColor(foreground, accent, urgent) {
    return resolveStateColor(pressedColorToken, foreground, accent, urgent, hoverStateColor(foreground, accent, urgent))
  }

  function focusStateColor(foreground, accent, urgent) {
    var role = String(focusColorToken || "").replace(/^\s+|\s+$/g, "").toLowerCase()
    if (role === "hover" || role === "hover-cursor" || role === "inherit")
      return hoverStateColor(foreground, accent, urgent)
    return resolveStateColor(focusColorToken, foreground, accent, urgent, hoverStateColor(foreground, accent, urgent))
  }

  function selectionStateColor(foreground, accent, urgent) {
    return resolveStateColor(selectionColorToken, foreground, accent, urgent, foreground || Commons.Color.foreground)
  }

  function normalFillFor(foreground, accent, urgent) { return Util.alpha(normalStateColor(foreground, accent, urgent), normalFillAlpha) }
  function hoverFillFor(foreground, accent, urgent) { return Util.alpha(hoverStateColor(foreground, accent, urgent), hoverFillAlpha) }
  function selectedFillFor(foreground, accent, urgent) { return Util.alpha(selectedStateColor(foreground, accent, urgent), selectedFillAlpha) }
  function pressedFillFor(foreground, accent, urgent) { return Util.alpha(pressedStateColor(foreground, accent, urgent), pressedFillAlpha) }
  function focusFillFor(foreground, accent, urgent) { return Util.alpha(focusStateColor(foreground, accent, urgent), focusFillAlpha) }
  function selectionFillFor(foreground, accent, urgent) { return Util.alpha(selectionStateColor(foreground, accent, urgent), selectionFillAlpha) }

  // An outline shows where a control is: the theme's opacity, or what 3:1 on
  // the surface (the background unless given) takes where that is more, as
  // Border.controlSpec does.
  function outlineFor(c, least, surface) {
    return Util.alpha(c, Commons.Color.alphaForContrast(c, surface || Commons.Color.background,
      Commons.Color.graphicContrast, least))
  }
  function normalBorderFor(foreground, accent, urgent) { return outlineFor(normalStateColor(foreground, accent, urgent), normalBorderAlpha) }
  function hoverBorderFor(foreground, accent, urgent) { return outlineFor(hoverStateColor(foreground, accent, urgent), hoverBorderAlpha) }
  function selectedBorderFor(foreground, accent, urgent) { return Util.alpha(selectedStateColor(foreground, accent, urgent), selectedBorderAlpha) }
  // The focus ring's color is the theme-wide Commons.Color.focus, never the
  // control's own foreground: it has to read on every surface.
  function focusBorderFor(foreground, accent, urgent) { return Util.alpha(Commons.Color.focus, focusBorderAlpha) }

  // Composite helpers for the focus > hover > normal priority chain used by
  // every form control surface (TextField, NumberField, Dropdown, Toggle,
  // etc.). Saves callers from re-writing the three-line ternary ladder for
  // fill / border / border-width on every Rectangle background. A focused
  // control paints the hover fill here; its ring is a FocusRing on top.
  function controlFill(focused, hot, foreground, accent) {
    if (focused) return focusFillFor(foreground, accent)
    if (hot) return hoverFillFor(foreground, accent)
    return normalFillFor(foreground, accent)
  }

  function controlBorder(focused, hot, foreground, accent) {
    if (focused) return focusBorderFor(foreground, accent)
    if (hot) return hoverBorderFor(foreground, accent)
    return normalBorderFor(foreground, accent)
  }

  function controlBorderWidth(focused, hot) {
    if (focused) return focusBorderWidth
    if (hot) return hoverBorderWidth
    return normalBorderWidth
  }

  // Convenience colors resolved against the foundational palette.
  readonly property color normalFill: normalFillFor(Commons.Color.foreground, Commons.Color.accent, Commons.Color.urgent)
  readonly property color hoverFill: hoverFillFor(Commons.Color.foreground, Commons.Color.accent, Commons.Color.urgent)
  readonly property color selectedFill: selectedFillFor(Commons.Color.foreground, Commons.Color.accent, Commons.Color.urgent)
  readonly property color pressedFill: pressedFillFor(Commons.Color.foreground, Commons.Color.accent, Commons.Color.urgent)
  readonly property color focusFillColor: focusFillFor(Commons.Color.foreground, Commons.Color.accent, Commons.Color.urgent)
  readonly property color normalBorderColor: normalBorderFor(Commons.Color.foreground, Commons.Color.accent, Commons.Color.urgent)
  readonly property color hoverBorderColor: hoverBorderFor(Commons.Color.foreground, Commons.Color.accent, Commons.Color.urgent)
  readonly property color selectedBorderColor: selectedBorderFor(Commons.Color.foreground, Commons.Color.accent, Commons.Color.urgent)
  readonly property color focusBorderColor: focusBorderFor(Commons.Color.foreground, Commons.Color.accent, Commons.Color.urgent)
  readonly property color selectedAccentFill: Util.alpha(Commons.Color.accent, selectedFillAlpha)
  readonly property color selectionFill: selectionFillFor(Commons.Color.foreground, Commons.Color.accent, Commons.Color.urgent)

  // ---------------------------------------------------------- opacity
  //
  // How strongly a colour is laid over a surface where it is not a control's
  // state: a pane's tint, a rule, a tinted box, a scrim. One of these names,
  // never a number (tools/style-check). A control's own states are the
  // fill and border alphas above, which a theme can change.
  readonly property QtObject opacity: QtObject {
    readonly property real faint: Commons.Color.paneTintAlpha   // a pane's tint: a sidebar, a log, a row at rest
    readonly property real quiet: 0.08   // a rule or a fill inside a surface
    readonly property real line: 0.12    // a divider, a track's empty part, the disc behind a picture
    readonly property real soft: 0.18    // the box behind an icon, a level's track, a drag's rectangle
    readonly property real ring: 0.28    // a ring at rest, a quiet border, a filter's selection
    readonly property real dim: 0.35     // a primary button that can't be used
    readonly property real mark: 0.45    // a tinted border, a bar's empty part on a popup
    readonly property real edge: 0.6     // the border of a message box, of a drag's rectangle
    readonly property real scrim: 0.7    // what dims a window behind a dialog
    readonly property real veil: 0.85    // the plate under a label on a picture
  }

  // ---------------------------------------------------------- spacing
  //
  // The spacing scale is the shell equivalent of rem for margins, gaps,
  // and padding. Components keep their existing proportions by asking for
  // the old pixel value through `Style.space(px)` (or `spaceReal(px)` for
  // fractional geometry); themes can make the shell denser or roomier
  // with `[spacing] scale`, or pin individual tokens.
  property real spacingScale: 1.0
  property bool spacingScaleWithFont: true
  property var spacingOverrides: ({})
  readonly property real effectiveSpacingScale: spacingScale * (spacingScaleWithFont ? fontScale : 1)

  function spaceReal(px) {
    var n = Number(px)
    if (!isFinite(n) || n <= 0) return 0
    return n * effectiveSpacingScale
  }

  function space(px) {
    var n = spaceReal(px)
    if (n <= 0) return 0
    return Math.max(1, Math.round(n))
  }

  // The size of a thing: a row's height, an icon's box, a window's width.
  // It grows with the text as the spacing scale does, and it is not a step
  // of that scale. Outside Commons/ and Ui/ a gap, a margin or a padding is
  // one of `spacing`'s named steps, and a size is `size(px)` or one of the
  // named sizes below (tools/style-check).
  function size(px) { return space(px) }
  function sizeReal(px) { return spaceReal(px) }

  function spacingToken(key, fallback) {
    var v = spacingOverrides[key]
    var n = Number(v)
    return (isFinite(n) && n >= 0) ? Math.round(n) : space(fallback)
  }

  readonly property QtObject spacing: QtObject {
    readonly property real scale: root.effectiveSpacingScale

    readonly property int hairline: root.space(1)
    readonly property int xxs: root.spacingToken("xxs", 2)
    readonly property int xs: root.spacingToken("xs", 3)
    readonly property int sm: root.spacingToken("sm", 4)
    readonly property int md: root.spacingToken("md", 6)
    readonly property int lg: root.spacingToken("lg", 8)
    readonly property int xl: root.spacingToken("xl", 10)
    readonly property int xxl: root.spacingToken("xxl", 12)
    readonly property int xxxl: root.spacingToken("xxxl", 14)
    readonly property int huge: root.spacingToken("huge", 18)
    // Two and three of `lg`, the gap between controls: the wide gaps (a
    // card's padding around one large thing, the room over a caption).
    readonly property int lg2: root.spacingToken("lg2", 16)
    readonly property int lg3: root.spacingToken("lg3", 24)

    readonly property int controlGap: root.spacingToken("control-gap", 8)
    readonly property int controlPaddingX: root.spacingToken("control-padding-x", 10)
    readonly property int controlPaddingY: root.spacingToken("control-padding-y", 6)
    readonly property int inputPaddingY: root.spacingToken("input-padding-y", 6)
    readonly property int controlHeight: root.spacingToken("control-height", 30)
    readonly property int popupRowHeight: root.spacingToken("popup-row-height", 28)
    readonly property int dropdownWidth: root.spacingToken("dropdown-width", 240)
    readonly property int searchableDropdownWidth: root.spacingToken("searchable-dropdown-width", 260)
    readonly property int numberFieldWidth: root.spacingToken("number-field-width", 120)
    readonly property int searchablePopupMinHeight: root.spacingToken("searchable-popup-min-height", 220)
    readonly property int rowGap: root.spacingToken("row-gap", 8)
    readonly property int rowPaddingX: root.spacingToken("row-padding-x", 12)
    readonly property int labelGap: root.spacingToken("label-gap", 4)
    readonly property int panelGap: root.spacingToken("panel-gap", 14)
    readonly property int panelPadding: root.spacingToken("panel-padding", 18)
    readonly property int popupPadding: root.spacingToken("popup-padding", 14)

    // Sizes the shell had been repeating as literals.
    readonly property int panelWidth: root.spacingToken("panel-width", 380)
    readonly property int panelWidthWide: root.spacingToken("panel-width-wide", 560)
    readonly property int sidebarWidth: root.spacingToken("sidebar-width", 200)
    // A window narrower than this (a tile beside other windows) has no room
    // for a sidebar beside its page: the sidebar goes behind the menu button
    // of a SidebarSwitcher at the top, and the page takes the whole width.
    readonly property int windowNarrow: root.spacingToken("window-narrow", 720)
    // A page at least this wide has its labels beside their controls; a
    // narrower one puts each label above its control.
    readonly property int formWide: root.spacingToken("form-wide", 560)
    // A page grows no wider than this in a window that does (a lone tile is
    // the whole screen): its controls end here, not a screen away from
    // their labels.
    readonly property int pageMaxWidth: root.spacingToken("page-max-width", 1000)
    readonly property int formLabelWidth: root.spacingToken("form-label-width", 170)
    // Where a form's controls start, from the page's left edge: after the
    // label column and its gap. Values in a page's lists start there too.
    readonly property int formControlColumn: formLabelWidth + xxl
    readonly property int actionButtonSize: root.spacingToken("action-button-size", 22)
    readonly property int heroGap: root.spacingToken("hero-gap", 14)
    // The column a row's leading icon stands in, centered: a panel's device
    // rows, the tray menu's marks.
    readonly property int iconColumn: root.spacingToken("icon-column", 22)
    // A panel's content grows no taller than this before it scrolls.
    readonly property int panelMaxHeight: root.spacingToken("panel-max-height", 560)
    // A dialog's card: the password prompt, a question, Files' dialogs, the menu.
    readonly property int dialogWidth: root.spacingToken("dialog-width", 420)
    // The least a dialog's button is wide, so OK and Cancel are one size.
    readonly property int dialogButtonWidth: root.spacingToken("dialog-button-width", 88)
    // The least a button at the end of a row is wide, so the buttons of the
    // rows above and below line up at both edges.
    readonly property int rowButtonWidth: root.spacingToken("row-button-width", 80)
    // What a list's row asks for before its list gives it the list's width.
    readonly property int rowWidth: root.spacingToken("row-width", 240)
    // A line of running text on a page grows no longer than this.
    readonly property int textMaxWidth: root.spacingToken("text-max-width", 620)
    // The title line of a card that is summoned over the desktop (the menu,
    // the clipboard, a reminder): a control's padding around the title.
    readonly property int cardHeaderHeight: Math.max(root.space(34), root.font.title + controlPaddingY * 2)
    // How far above the screen's lower edge the OSD stands, and the lock
    // screen's messages with it.
    readonly property int osdBottomMargin: root.spacingToken("osd-bottom-margin", 67)
  }

  // ---------------------------------------------------------- shape
  //
  // `surface` is for things that stand on their own: cards, windows, panels,
  // dialogs, tooltips. `control` is for what sits inside one (buttons, rows,
  // fields), a little tighter so nested corners stay inside their container's.
  readonly property QtObject radius: QtObject {
    readonly property int surface: root.cornerRadius
    readonly property int control: Math.min(root.cornerRadius, root.space(4))
  }

  // The least a pointer target takes, in px (WCAG 2.5.8). A control drawn
  // smaller takes clicks this far around it: its look keeps its size.
  readonly property int minTarget: 24
  function targetOutset(size) { return Math.max(0, (minTarget - size) / 2) }

  readonly property QtObject border: QtObject {
    // Popups, the menu, polkit, notifications, the OSD.
    readonly property int surface: Math.max(1, root.space(2))
    // Controls, cards and tooltips.
    readonly property int control: root.normalBorderWidth
  }

  // ---------------------------------------------------------- motion
  //
  // Durations in ms; pass them through Style.duration() so reduced motion
  // turns them off. fast: hover and color changes. base: opening, morphing,
  // moving. slow: a notification sliding in, a progress fill.
  readonly property QtObject motion: QtObject {
    readonly property int fast: 120
    readonly property int base: 200
    readonly property int slow: 320
  }

  // ---------------------------------------------------------- typography
  //
  // Two fonts (D-149). `fontFamily` is for everything read as text: labels,
  // headings, menus, messages. It is the interface font of Settings › Fonts
  // (GNOME's font-name, `karchy font app set`), so the shell and the apps
  // read alike; "sans-serif" stands in until that is read, and where it
  // can't be. `monoFontFamily` is for what is typed or read as code: key
  // names, addresses, paths and file names, commands. It is fontconfig's
  // "monospace", which `karchy font set` chooses, as in the terminals.
  // Themes can override per-token via [font] in shell.toml, but the
  // families stay system-wide.
  property string fontFamily: "sans-serif"
  readonly property string monoFontFamily: "monospace"

  // The concrete family `monospace` resolves to right now, e.g.
  // "Noto Sans Mono". Bind `font.family` to `fontFamily` (so the
  // alias path keeps working when the user runs `karchy font set`), but
  // read `resolvedFontFamily` when you want to *display* what's drawing.
  property string resolvedFontFamily: "monospace"

  // The only sanity floor is 1px. Themes and users can make this as large
  // as they like; if the shell gets ridiculous, that's their call.
  property int fontBaseSize: 12

  property var fontOverrides: ({})
  property var barOverrides: ({})
  property bool barScaleWithFont: true
  // Settings › Appearance › Bar size (bar.size in shell.json, set by the shell
  // host). Large draws the bar, its icons and its text this much bigger, over
  // whatever the theme sets; panels keep their size.
  property bool barLarge: false
  readonly property real barScale: barLarge ? 1.3 : 1
  readonly property real fontScale: Math.max(1 / 12, fontBaseSize / 12)

  function fontPx(mult) {
    return Math.max(1, Math.round(fontBaseSize * mult))
  }

  function fontToken(key, fallback) {
    var v = fontOverrides[key]
    var n = Number(v)
    return (isFinite(n) && n > 0) ? Math.round(n) : fallback
  }

  function barToken(key, fallback) {
    var v = barOverrides[key]
    var n = Number(v)
    var base = (isFinite(n) && n > 0) ? n : fallback
    if (barScaleWithFont) base *= fontScale
    return Math.max(1, Math.round(base * barScale))
  }

  function boolToken(value, fallback) {
    if (value === undefined || value === null) return fallback
    var s = String(value).replace(/^\s+|\s+$/g, "").toLowerCase()
    if (s === "true" || s === "1" || s === "yes" || s === "on") return true
    if (s === "false" || s === "0" || s === "no" || s === "off") return false
    return fallback
  }

  // The menu, polkit, emojis, and clipboard surfaces honor an
  // KARCHY_MENU_FONT override for users who want a different family on the
  // summoned popups than on the bar. Resolved once at startup; an empty env
  // value falls back to the shared fontconfig alias.
  readonly property string menuFontFamily: {
    var override = Quickshell.env("KARCHY_MENU_FONT")
    return (override && override.length > 0) ? override : fontFamily
  }

  readonly property QtObject font: QtObject {
    readonly property string family: root.fontFamily
    readonly property string mono: root.monoFontFamily
    readonly property string resolvedFamily: root.resolvedFontFamily
    readonly property string menuFamily: root.menuFontFamily
    readonly property int baseSize: root.fontBaseSize

    // Type roles (docs/architecture.md, "Shell design foundations"):
    // pageTitle = heading bold, one per view; title = title bold; body;
    // secondary = bodySmall in Color.secondaryText; label = caption bold caps
    // with `labelSpacing`, for section headers. A status line (a page header's, a
    // panel hero's) is the secondary role, written as a sentence.
    // Nothing people read is smaller than caption, 11px at the default size.
    readonly property int caption:      root.fontToken("caption",       root.fontPx(0.917))   // 11
    readonly property int bodySmall:    root.fontToken("body-small",    root.fontPx(0.917))   // 11
    readonly property int body:         root.fontToken("body",          root.fontPx(1.0))     // 12
    readonly property int subtitle:     root.fontToken("subtitle",      root.fontPx(1.083))   // 13
    readonly property int title:        root.fontToken("title",         root.fontPx(1.167))   // 14
    readonly property int heading:      root.fontToken("heading",       root.fontPx(1.333))   // 16
    readonly property int display:      root.fontToken("display",       root.fontPx(2.0))     // 24
    readonly property int displayLarge: root.fontToken("display-large", root.fontPx(2.333))   // 28

    // Symbols Nerd Font Mono fills its em, and a Material icon's ink is about
    // 5/6 of it, so an icon one step above the text it sits beside matches
    // that text's capitals and stems instead of towering over them.
    readonly property int iconSmall:    root.fontToken("icon-small",    root.fontPx(0.833))   // 10, inline with body
    readonly property int icon:         root.fontToken("icon",          root.fontPx(1.083))   // 13, rows and buttons
    readonly property int iconLarge:    root.fontToken("icon-large",    root.fontPx(1.333))   // 16, dialogs
    readonly property int iconHero:     root.fontToken("icon-hero",     root.fontPx(1.833))   // 22, panel and page heroes

    // Letter spacing of the caps `label` role, growing with the text.
    readonly property real labelSpacing: root.spaceReal(1.2)
  }

  readonly property QtObject bar: QtObject {
    readonly property int sizeHorizontal: root.barToken("size-horizontal", 26)
    readonly property int sizeVertical:   root.barToken("size-vertical",   28)
    // Calibrated notch cutout height in logical px, for panels whose real
    // cutout differs from the derived default (see BarModel.notchHeight).
    // 0 means derive it. Physical alignment, so it never scales with font.
    readonly property int notchHeight: {
      var v = Number(root.barOverrides["notch-height"])
      return (isFinite(v) && v > 0) ? Math.round(v) : 0
    }
    // A floating bar's gap to its screen edges and its corner rounding. They
    // follow the windows (gapsOut, cornerRadius) unless the theme sets them.
    readonly property int floatMargin: {
      var v = Number(root.barOverrides["float-margin"])
      return ("float-margin" in root.barOverrides && isFinite(v) && v >= 0) ? Math.round(v) : root.gapsOut
    }
    readonly property int floatRadius: {
      var v = Number(root.barOverrides["float-radius"])
      return ("float-radius" in root.barOverrides && isFinite(v) && v >= 0) ? Math.round(v) : root.cornerRadius
    }
    readonly property int iconSlot:      root.barToken("icon-slot",       27)
    readonly property int iconCanvas:     root.barToken("icon-canvas",     16)
    readonly property int iconFont:       root.barToken("icon-font",       13)
    readonly property int iconSize:       Math.min(iconCanvas, root.barToken("icon-size", 12))
    readonly property int statusSlot:     root.barToken("status-slot",     21)
    // Text on the bar and the small icon beside it: the font roles, grown
    // with a large bar.
    readonly property int text:           Math.max(1, Math.round(root.font.body * root.barScale))
    readonly property int iconSmall:      Math.max(1, Math.round(root.font.iconSmall * root.barScale))
  }

  // Off with Hyprland's own animations, which Settings › Accessibility ›
  // Animation effects turns off (D-341). Every shell animation runs for
  // Style.duration(ms), which is then 0, so nothing is drawn in between.
  property bool reduceMotion: false

  function duration(ms) {
    return reduceMotion ? 0 : ms
  }

  // A strong ease-out, for anything appearing or moving in answer to the
  // pointer: it starts at once and settles without a bounce.
  readonly property var easeOut: [0.23, 1.0, 0.32, 1.0, 1.0, 1.0]

  function refresh() {
    hyprctlProc.running = true
    gapsOutProc.running = true
    animationsProc.running = true
  }

  function scheduleRefresh() {
    refreshTimer.restart()
  }

  function applyRoundingJson(raw) {
    try {
      var json = JSON.parse(raw || "{}")
      var n = Number(json.int)
      if (isFinite(n) && n >= 0) cornerRadius = n
    } catch (e) {
      // hyprctl missing / Hyprland not running — leave the previous value.
    }
  }

  function applyGapsOutJson(raw) {
    try {
      var json = JSON.parse(raw || "{}")
      var css = String(json.css || "")
      var parts = css.match(/-?\d+(?:\.\d+)?/g) || []
      var n = parts.length > 0 ? Number(parts[0]) : Number(json.int)
      if (isFinite(n) && n >= 0) gapsOut = Math.max(0, Math.round(n / 2))
    } catch (e) {
      // hyprctl missing / Hyprland not running — leave the previous value.
    }
  }

  // Pull typography, bar dimensions, state tokens, and spacing out of the
  // shell.toml dict that Color already parsed. Called by Commons.Color.loadShell so
  // a single parse pass feeds both singletons.
  function applyShellValues(values) {
    var fontOut = {}
    var barOut = {}
    var styleOut = {}
    var spacingOut = {}
    var nextBase = 12
    var nextSpacingScale = 1.0
    var nextSpacingScaleWithFont = true
    var nextBarScaleWithFont = true
    var v = values || {}
    for (var fullKey in v) {
      var dot = fullKey.indexOf(".")
      if (dot < 0) continue
      var section = fullKey.substr(0, dot)
      var key = fullKey.substr(dot + 1)
      var raw = v[fullKey]
      if (section === "font") {
        var ival = parseInt(raw, 10)
        if (!isFinite(ival)) continue
        if (key === "base-size") nextBase = ival
        else fontOut[key] = ival
      } else if (section === "bar") {
        if (key === "scale-with-font") {
          nextBarScaleWithFont = boolToken(raw, nextBarScaleWithFont)
        } else if (key === "size-horizontal" || key === "size-vertical" || key === "notch-height"
          || key === "icon-slot" || key === "icon-canvas" || key === "icon-font"
          || key === "icon-size" || key === "status-slot"
          || key === "float-margin" || key === "float-radius") {
          var b = parseInt(raw, 10)
          if (isFinite(b)) barOut[key] = b
        }
      } else if (section === "spacing") {
        if (key === "scale-with-font") {
          nextSpacingScaleWithFont = boolToken(raw, nextSpacingScaleWithFont)
        } else {
          var fval = parseFloat(raw)
          if (!isFinite(fval)) continue
          if (key === "scale") nextSpacingScale = fval
          else spacingOut[key] = fval
        }
      } else if (section === "controls" || section === "style") {
        // Strings are passed through; styleRawNum/styleString coerce on read.
        // [style] is the legacy name for [controls].
        styleOut[key] = raw
      }
    }
    // Keep only a 1px sanity floor. Per-token overrides aren't clamped
    // either — a theme that wants display-large = 64 should be allowed to
    // ship it.
    if (!isFinite(nextBase) || nextBase < 1) nextBase = 1
    if (!isFinite(nextSpacingScale) || nextSpacingScale < 0) nextSpacingScale = 1.0
    spacingScale = nextSpacingScale
    spacingScaleWithFont = nextSpacingScaleWithFont
    fontBaseSize = nextBase
    fontOverrides = fontOut
    barOverrides = barOut
    barScaleWithFont = nextBarScaleWithFont
    spacingOverrides = spacingOut
    styleOverrides = styleOut
  }

  property Process hyprctlProc: Process {
    id: hyprctlProc
    command: ["hyprctl", "-j", "getoption", "decoration:rounding"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.applyRoundingJson(text)
    }
  }

  property Process animationsProc: Process {
    id: animationsProc
    command: ["hyprctl", "-j", "getoption", "animations:enabled"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        try {
          root.reduceMotion = JSON.parse(text || "{}").bool === false
        } catch (e) {
          // hyprctl missing / Hyprland not running — leave the previous value.
        }
      }
    }
  }

  // A reload is when the animations toggle, a theme or the user's own config
  // lands, and Hyprland only announces it once the new values are in effect.
  property Connections hyprlandEvents: Connections {
    target: Hyprland
    function onRawEvent(event) {
      if (event && String(event.name) === "configreloaded") root.refresh()
    }
  }

  property Process gapsOutProc: Process {
    id: gapsOutProc
    command: ["hyprctl", "-j", "getoption", "general:gaps_out"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.applyGapsOutJson(text)
    }
  }

  // Resolve the fontconfig alias to a concrete family name. `karchy font
  // set <name>` writes ~/.local/state/karchy/fontconfig/font.conf and
  // restarts the shell; both that file and a hand-written fonts.conf are
  // watched so manual edits propagate too.
  function resolveFontFamily() {
    fcMatchProc.running = true
  }

  property Process fcMatchProc: Process {
    id: fcMatchProc
    command: ["fc-match", "-f", "%{family[0]}", "monospace"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var name = String(text || "").trim()
        if (name.length > 0) root.resolvedFontFamily = name
      }
    }
  }

  // The interface font: read at start, and again whenever GNOME's setting
  // changes, so a choice made in Settings › Fonts or with `karchy font app
  // set` reaches the shell at once. "monospace" there (the choice that
  // follows the monospace font) is a family too.
  property Process interfaceFontProc: Process {
    id: interfaceFontProc
    command: ["karchy-font-app-current"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var name = String(text || "").trim()
        root.fontFamily = name.length > 0 ? name : "sans-serif"
      }
    }
  }

  property Process interfaceFontWatch: Process {
    command: ["setpriv", "--pdeathsig", "TERM", "gsettings", "monitor", "org.gnome.desktop.interface", "font-name"]
    running: true
    stdout: SplitParser { onRead: function(line) { interfaceFontProc.running = true } }
  }

  property FileView fontconfigFile: FileView {
    path: Quickshell.env("HOME") + "/.config/fontconfig/fonts.conf"
    watchChanges: true
    printErrors: false
    onFileChanged: root.resolveFontFamily()
    onLoaded: root.resolveFontFamily()
    onLoadFailed: root.resolveFontFamily()
  }

  property FileView karchyFontFile: FileView {
    path: Quickshell.env("HOME") + "/.local/state/karchy/fontconfig/font.conf"
    watchChanges: true
    printErrors: false
    onFileChanged: root.resolveFontFamily()
  }

  // Re-poll Hyprland a beat after either input file changes. Hyprland's
  // auto-reload runs asynchronously when its sourced .lua files change,
  // so racing it with an immediate hyprctl gives the old value. 200ms is
  // generous enough for Hyprland to settle without being user-visible.
  property Timer refreshTimer: Timer {
    id: refreshTimer
    interval: 200
    repeat: false
    onTriggered: root.refresh()
  }

  // `karchy toggle window-gaps` creates/removes this flag file. Hyprland
  // reloads its config when sourced files change, then hyprctl reflects
  // the new effective value.
  property FileView windowNoGapsToggle: FileView {
    path: Quickshell.env("HOME") + "/.local/state/karchy/toggles/hypr/window-no-gaps.lua"
    watchChanges: true
    printErrors: false
    onFileChanged: refreshTimer.restart()
    onLoaded: refreshTimer.restart()
    onLoadFailed: refreshTimer.restart()
  }

  Component.onCompleted: {
    refresh()
    resolveFontFamily()
    interfaceFontProc.running = true
  }
}
