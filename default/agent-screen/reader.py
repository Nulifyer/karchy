#!/usr/bin/env python3
"""Reads what programs say is in their windows, through AT-SPI, the service
screen readers use. The keeper starts it on an agent's screen and asks it in
lines of JSON; a program that doesn't answer hangs this process, never the
screen, and the keeper starts it again.

  {"pids": [...], "text": false}        every item of those programs' windows
  {"look": key, "under": false}         one item again: its box and states, and
                                        whether something is over it
  {"press": key}                        press it through the program

A key is [bus name, object path], a thing's identity while it exists.
"""

import json
import sys
import time

import gi

gi.require_version("Atspi", "2.0")
from gi.repository import Atspi, GLib

WINDOW = Atspi.CoordType.WINDOW
S = Atspi.StateType
MOST, LONGEST = 6000, 8.0   # things looked at, and seconds, for one list
# AT-SPI's roles in the words of the list. What isn't here is no item.
ROLES = {
    "button": "button", "push button": "button", "push button menu": "button", "toggle button": "toggle", "check box": "checkbox",
    "radio button": "radio", "switch": "switch", "check menu item": "menu item", "radio menu item": "menu item", "menu item": "menu item",
    "tearoff menu item": "menu item", "menu": "menu", "combo box": "dropdown", "entry": "field", "text": "field", "password text": "password",
    "autocomplete": "field", "spin button": "number", "slider": "slider", "scroll bar": None, "page tab": "tab", "link": "link",
    "list item": "row", "tree item": "row", "table cell": "cell", "table row": "row", "column header": "header", "table column header": "header",
    "row header": "header", "table row header": "header", "icon": "icon", "color chooser": "color", "date editor": "field", "dial": "slider", "expander": "expander", "editbar": "field",
    "terminal": "terminal", "document text": "field", "toggle switch": "switch",
}
TEXTS = {"label", "static", "heading", "paragraph", "caption", "status bar", "alert", "notification", "info bar", "tool tip", "description value",
         "description term", "text leaf", "progress bar", "level bar", "block quote", "section", "image", "title bar"}
# What shows only a part of what is inside it.
CLIPS = {"scroll pane", "viewport", "list", "list box", "tree", "tree table", "table", "document web", "document frame", "document text",
         "internal frame", "layered pane", "icon view"}
# What may be drawn somewhere else than the program says: on a surface of its
# own, or over the window.
POPUPS = {"menu", "popup menu", "window", "tool tip", "dialog", "alert"}
PRESSES = {"click", "press", "activate", "toggle", "clicked", "jump", "check", "uncheck", "select", "open", ""}


def safe(call, *args, default=None):
    try:
        return call(*args)
    except GLib.Error:
        return default


def key(node):
    return [node.app.bus_name if node.app else "", node.path]


def extents(node):
    face = safe(node.get_component_iface)
    box = face and safe(face.get_extents, WINDOW)
    return [box.x, box.y, box.width, box.height] if box else None


def overlap(a, b):
    if a is None or b is None:
        return a or b
    x, y = max(a[0], b[0]), max(a[1], b[1])
    return [x, y, min(a[0] + a[2], b[0] + b[2]) - x, min(a[1] + a[3], b[1] + b[3]) - y]


def shorten(text, most=120):
    return " ".join((text or "").replace("￼", " ").split())[:most]


def text_of(node, most=400):
    face = safe(node.get_text_iface)
    if not face:
        return None
    return safe(Atspi.Text.get_text, face, 0, min(most, safe(Atspi.Text.get_character_count, face, default=0)), default=None)


def labelled(node):
    for relation in safe(node.get_relation_set, default=[]) or []:
        if relation.get_relation_type() == Atspi.RelationType.LABELLED_BY:
            return " ".join(filter(None, (shorten(safe(relation.get_target(i).get_name) or text_of(relation.get_target(i)))
                                          for i in range(relation.get_n_targets()))))
    return ""


def inner_text(node, depth=0):
    """The words inside a row or button that has no name of its own."""
    words = []
    for i in range(min(safe(node.get_child_count, default=0), 12)):
        child = safe(node.get_child_at_index, i)
        if child is None or safe(child.get_role_name) in POPUPS:
            continue
        name = shorten(safe(child.get_name) or "")
        if name and name not in words:
            words.append(name)
        elif depth < 3:
            words.append(inner_text(child, depth + 1))
    return " ".join(filter(None, words))[:120]


def value_of(node, role, states):
    if role == "password":
        count = node.get_text_iface() and safe(Atspi.Text.get_character_count, node.get_text_iface(), default=0)
        return "•" * min(count or 0, 12)
    if role in ("field", "terminal"):
        text = text_of(node) or ""
        return shorten(text[-300:] if role == "terminal" else text)
    if role in ("number", "slider", "splitter") or safe(node.get_role_name) in ("progress bar", "level bar"):
        face = safe(node.get_value_iface)
        number = face and safe(Atspi.Value.get_current_value, face)
        return f"{number:g}" if number is not None else shorten(text_of(node))
    if role == "cell":
        return shorten(text_of(node))
    if role == "dropdown":
        picked = safe(node.get_selection_iface) and safe(node.get_selection_iface().get_selected_child, 0)
        text = text_of(node)
        return shorten((picked and safe(picked.get_name)) or text or "")
    return ""


def states_of(states):
    words = []
    for state, word in ((S.FOCUSED, "focused"), (S.CHECKED, "checked"), (S.PRESSED, "pressed"), (S.SELECTED, "selected"), (S.EXPANDED, "open"),
                        (S.INDETERMINATE, "partly"), (S.READ_ONLY, "read-only")):
        if states.contains(state):
            words.append(word)
    if not states.contains(S.SENSITIVE) and not states.contains(S.ENABLED):
        words.append("disabled")
    return words


def describe(node, toolkit, texts=False):
    """One item, or None when the node is none."""
    name_of_role = safe(node.get_role_name) or ""
    states = safe(node.get_state_set)
    if states is None:
        return None
    role = ROLES.get(name_of_role)
    name = shorten(safe(node.get_name))
    face = None
    if role == "field" and not states.contains(S.EDITABLE):
        role = None if not states.contains(S.FOCUSABLE) or name_of_role != "entry" else role
    if name_of_role == "separator" and states.contains(S.FOCUSABLE):
        role = "splitter"  # a line between two panes that drags to resize them
    if role in ("icon", "cell", "row", "header") and not (name or states.contains(S.FOCUSABLE) or states.contains(S.SELECTABLE)):
        role = None if role == "icon" else role
    if role is None and states.contains(S.FOCUSABLE) and name_of_role in ("label", "panel", "section", "static", "image", "unknown", "filler", "grouping"):
        # Something made clickable by hand; say so only if it can be pressed.
        face = safe(node.get_action_iface)
        if face and safe(Atspi.Action.get_n_actions, face, default=0):
            role = "button" if name_of_role != "label" else None if states.contains(S.READ_ONLY) or toolkit == "Qt" else "link"
    if role is None:
        if not texts or name_of_role not in TEXTS:
            return None
        role = "text"
        name = name or shorten(text_of(node))
        if not name:
            return None
    if not name:
        name = labelled(node) or shorten(safe(node.get_description))
    if not name and role in ("row", "cell", "button", "toggle", "link", "tab", "menu item", "dropdown", "radio", "checkbox"):
        name = inner_text(node)
    # What is written on it, where its name says it at more length.
    written = inner_text(node) if toolkit == "GTK" and role != "text" else ""
    return {"key": key(node), "role": role, "name": name, "written": written if written != name else "", "states": states_of(states), "value": value_of(node, role, states),
            "box": extents(node), "toolkit": toolkit, "atspi": name_of_role, "showing": states.contains(S.SHOWING) and states.contains(S.VISIBLE)}


known = {}     # what the last list held: key → the live object
holders = {}   # the same key → the page or window it is asked about
modal = {}     # the same key → the page's modal dialog it is in, drawn over all else there


class Full(Exception):
    pass


def same_thing(outer, inner):
    """A row and the link that fills it, a menu button and the button in it."""
    if outer["name"] and inner["name"] and not (outer["name"] == inner["name"] or inner["name"] * 2 == outer["name"].replace(" ", "", 1)
                                                or outer["name"] == f"{inner['name']} {inner['name']}"):
        return False
    return outer["box"] == inner["box"] or outer["role"] in ("row", "cell") and bool(inner["name"])


def read(pids, texts):
    """The top-level windows of these programs and the items in each."""
    end, looked, windows, partial = time.monotonic() + LONGEST, 0, [], False
    dialogs_of = {}   # an item's key → its page's key, and the dialogs it is in

    def walk(node, window, clip, depth, within, parent, outer, page, dialogs=()):
        nonlocal looked
        looked += 1
        if looked > MOST or time.monotonic() > end:
            raise Full
        states = safe(node.get_state_set)
        if states is None or depth > 60 or (depth and not states.contains(S.SHOWING) and not states.contains(S.VISIBLE)):
            return
        role = safe(node.get_role_name) or ""
        item = describe(node, window["toolkit"], texts) if depth else None
        if item and item["role"] == "menu" and not (within and within[0] in ("menu", "popup menu")) and \
                safe((safe(node.get_parent) or node).get_role_name) not in ("menu bar", "tool bar"):
            item = None  # an open menu itself; its items are what to click
        # Chromium says a menu that hangs out of its bar isn't showing.
        if item and (item["showing"] or window["toolkit"] == "Chromium" and within and within[0] in ("menu", "popup menu") and states.contains(S.VISIBLE)):
            seen = overlap(item["box"], clip)
            item["clipped"] = bool(clip) and (seen[2] < min(4, item["box"][2] or 4) or seen[3] < min(4, item["box"][3] or 4)) if item["box"] else False
            item["seen"] = seen
            if item["role"] == "menu item" and within is None and parent and safe((safe(node.get_parent) or node).get_role_name) != "menu bar":
                item["within"] = ["menu", *parent]  # GTK 3 hangs a menu's items on its button
            else:
                item["within"] = within
            item["parent"], item["page"] = parent, page is not None
            known[tuple(item["key"])] = node
            dialogs_of[tuple(item["key"])] = (page and tuple(key(page)), dialogs)
            if not (item["within"] and (item["within"][0] not in ("dialog", "alert") or window["toolkit"] == "Qt")) and window["toolkit"] != "GTK":
                holders[tuple(item["key"])] = page or known[tuple(window["key"])]
            if outer and item["role"] != "text" and outer["role"] != "field" and same_thing(outer, item):
                # One thing to click, said twice: keep the inner one, which
                # takes the click, with what either says of it.
                item["states"] = list(dict.fromkeys(outer["states"] + item["states"]))
                item["name"] = item["name"] or outer["name"]
                if outer in window["items"]:
                    window["items"].remove(outer)
            window["items"].append(item)
            outer = item if item["role"] != "text" else outer
        if role in CLIPS:
            box = extents(node)
            if box and box[2] > 0 and box[3] > 0:
                clip = overlap(clip, box)
        if depth == 1 and window["toolkit"] == "Gecko" and role in ("panel", "menu", "popup menu"):
            # Firefox leaves its menus out when asked what is at a point.
            box = extents(node)
            if box and 0 < box[2] < window["box"][2] and box[3] > 0:
                page = node
                window["over"].append(box)
        if role in ("document web", "document frame"):
            page = page or node
        if depth and role in POPUPS:
            within = [role, *key(node)]
            clip = None  # nothing around it cuts it off
        if depth and role in ("dialog", "alert"):
            dialogs = (*dialogs, tuple(key(node)))
            if page is not None and states.contains(S.MODAL):
                # A page's own modal dialog, drawn over the page.
                window["modals"].append((tuple(key(page)), tuple(key(node))))
        count = safe(node.get_child_count, default=0)
        if item and item["role"] in ("dropdown",) and not states.contains(S.EXPANDED):
            return
        for i in range(min(count, 2000)):
            child = safe(node.get_child_at_index, i)
            if child is not None:
                walk(child, window, clip, depth + 1, within, key(node), outer, page, dialogs)

    known.clear()
    holders.clear()
    modal.clear()
    desktop = Atspi.get_desktop(0)
    for i in range(safe(desktop.get_child_count, default=0)):
        app = safe(desktop.get_child_at_index, i)
        if app is None or safe(app.get_process_id) not in pids:
            continue
        toolkit = safe(app.get_toolkit_name) or ""
        for j in range(safe(app.get_child_count, default=0)):
            top = safe(app.get_child_at_index, j)
            states = top and safe(top.get_state_set)
            if not states or not (states.contains(S.SHOWING) or states.contains(S.VISIBLE)):
                continue
            window = {"key": key(top), "pid": app.get_process_id(), "toolkit": toolkit, "title": safe(top.get_name) or "", "role": safe(top.get_role_name),
                      "box": extents(top), "active": states.contains(S.ACTIVE), "items": [], "over": [], "modals": []}
            windows.append(window)
            known[tuple(window["key"])] = top
            try:
                walk(top, window, None, 0, None, None, None, None)
            except Full:
                partial = True
                break
    end = time.monotonic() + 2
    for window in windows:
        modals = window.pop("modals")
        for item in window["items"]:
            page, dialogs = dialogs_of.get(tuple(item["key"]), (None, ()))
            # Under a page's modal dialog, outside it: its backdrop takes the click.
            below = bool(page) and any(p == page and d not in dialogs for p, d in modals)
            over = [d for p, d in modals if p == page and d in dialogs]
            if over:
                modal[tuple(item["key"])] = over[-1]
            if item["role"] != "text" and not item["clipped"] and item["box"] and time.monotonic() < end:
                x, y = item["box"][0] + item["box"][2] // 2, item["box"][1] + item["box"][3] // 2
                holder = holders.get(tuple(item["key"]))
                item["covered"] = covered(item["key"], item["box"], 0.004 if window["toolkit"] == "Chromium" else 0) or holder is not None and any(
                    b[0] <= x < b[0] + b[2] and b[1] <= y < b[1] + b[3] and extents(holder) != b for b in window["over"])
            if below:
                item["covered"] = True
    return {"windows": windows, "partial": partial, "looked": looked}


def covered(wanted, box, wait):
    """Whether the program says something else is at this item's middle: a
    panel over the window, for one. Not asked of GTK 4, which answers from the
    same wrong places it gives, nor of what floats. Chromium guesses first and
    knows a moment later, so it is asked twice.

    What contains the item doesn't count: the program can't say more there.
    Nor does a panel with nothing in it: Electron lays an invisible one over
    its pages. For the same reason a page is asked about what is on it."""
    node, top = known[tuple(wanted)], holders.get(tuple(wanted))
    if top is None:
        return False
    found, x, y = top, box[0] + box[2] // 2, box[1] + box[3] // 2
    if wait:
        safe(top.get_component_iface().get_accessible_at_point, x, y, WINDOW)
        time.sleep(wait)
    for _ in range(40):
        face = safe(found.get_component_iface)
        inner = face and safe(face.get_accessible_at_point, x, y, WINDOW)
        if inner is None or not inner.path or key(inner) == key(found):
            break
        found = inner
    under = key(found)
    if under == wanted or found is top:
        return False
    if safe(found.get_role_name) == "panel" and not safe(found.get_name) and not safe(found.get_child_count, default=0):
        return False
    if within(found, wanted) or within(node, under):
        return False
    # In a page's modal dialog only the dialog can be over it. Chromium says
    # for a moment that what slides in under the dialog is there.
    dialog = modal.get(tuple(wanted))
    return dialog is None or within(found, list(dialog))


def within(node, outer):
    """Whether the thing with the key outer contains this node."""
    up = safe(node.get_parent)
    for _ in range(60):
        if up is None:
            return False
        if key(up) == outer:
            return True
        up = safe(up.get_parent)
    return False


def look(wanted, under):
    node = known.get(tuple(wanted))
    states = node and safe(node.get_state_set)
    if not states or states.contains(S.DEFUNCT):
        return {"gone": True}
    box = extents(node)
    return {"box": box, "states": states_of(states), "showing": states.contains(S.SHOWING),
            "covered": under and box and covered(wanted, box, 0.04)}


def press(wanted):
    """Do what a click would, through the program itself."""
    node = known.get(tuple(wanted))
    face = node and safe(node.get_action_iface)
    for i in range(min(safe(Atspi.Action.get_n_actions, face, default=0) if face else 0, 5)):
        if (safe(Atspi.Action.get_action_name, face, i) or "").lower() in PRESSES:
            return {"pressed": bool(safe(Atspi.Action.do_action, face, i))}
    return {"pressed": False}


def main():
    Atspi.init()
    Atspi.set_timeout(1500, 4000)
    for line in sys.stdin:
        request = json.loads(line)
        try:
            if "look" in request:
                reply = look(request["look"], request.get("under", False))
            elif "press" in request:
                reply = press(request["press"])
            else:
                reply = read(set(request["pids"]), request.get("text", False))
        except Exception as error:  # the keeper says it; the next question is a new one
            reply = {"error": f"{type(error).__name__}: {error}"}
        print(json.dumps(reply), flush=True)


if __name__ == "__main__":
    main()
