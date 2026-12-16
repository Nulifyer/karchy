"""Key names as people write them (ctrl+shift+t, super, enter), for `key`
and the modifiers of a click."""

from wayland import ALT, CTRL, SHIFT, SUPER

NAMES = {"enter": "Return", "return": "Return", "esc": "Escape", "escape": "Escape", "tab": "Tab", "space": "space",
         "spc": "space", "backspace": "BackSpace", "delete": "Delete", "del": "Delete", "insert": "Insert", "ins": "Insert",
         "home": "Home", "end": "End", "pageup": "Prior", "page_up": "Prior", "pgup": "Prior", "pagedown": "Next",
         "page_down": "Next", "pgdn": "Next", "up": "Up", "down": "Down", "left": "Left", "right": "Right",
         "menu": "Menu", "print": "Print", "printscreen": "Print", "capslock": "Caps_Lock"}
MODIFIERS = {"ctrl": ("Control_L", CTRL), "control": ("Control_L", CTRL), "shift": ("Shift_L", SHIFT), "alt": ("Alt_L", ALT),
             "super": ("Super_L", SUPER), "win": ("Super_L", SUPER), "meta": ("Super_L", SUPER), "meta_l": ("Super_L", SUPER)}


class UnknownKey(Exception):
    pass


def parse(combo, keymap):
    """[(evdev code, the modifier it is)] of a combo, modifiers first."""
    if len(combo) == 1:
        parts = [combo]
    elif combo.endswith("++"):
        parts = [*combo[:-2].split("+"), "+"]
    else:
        parts = combo.split("+" if "+" in combo else "-")
    keys = []
    for part in parts:
        if not part:
            raise UnknownKey(combo)
        low = part.lower()
        if low in MODIFIERS:
            name, modifier = MODIFIERS[low]
            keys.append((keymap.codes[name][0], modifier))
            continue
        if len(part) == 1:
            (code, shifted), _ = keymap.of_char(low)
        elif low in NAMES:
            code, shifted = keymap.codes[NAMES[low]][0], 0
        elif low[0] == "f" and low[1:].isdecimal() and f"F{int(low[1:])}" in keymap.codes:
            code, shifted = keymap.codes[f"F{int(low[1:])}"][0], 0
        else:
            raise UnknownKey(combo)
        if shifted and not any(m == SHIFT for _, m in keys):
            keys.append((keymap.codes["Shift_L"][0], SHIFT))
        keys.append((code, 0))
    return sorted(dict.fromkeys(keys), key=lambda k: not k[1])
