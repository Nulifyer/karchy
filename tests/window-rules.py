#!/usr/bin/env python3
"""Which windows tile and which float on a tiling workspace: karchy's real
rules (default/hypr/apps) for a window of a class that opens with a title,
matched as Hyprland does: in full, a later rule over an earlier one, and by the
tags other rules give the window.

Run: python3 tests/window-rules.py [repository]   (needs lua)
"""
import json
import re
import subprocess
import sys
from pathlib import Path

REPO = Path(sys.argv[1] if len(sys.argv) > 1 else Path(__file__).resolve().parent.parent)

DUMP = r"""
package.path = arg[1] .. "/?.lua;" .. package.path
local anything
anything = setmetatable({}, { __index = function() return anything end, __call = function() return anything end })
local function quote(text)
  return '"' .. text:gsub('[%c"\\]', function(c) return string.format("\\u%04x", c:byte()) end) .. '"'
end
local function text(value)
  if type(value) ~= "table" then return type(value) == "string" and quote(value) or tostring(value) end
  local out = {}
  for key, item in pairs(value) do out[#out + 1] = quote(tostring(key)) .. ":" .. text(item) end
  return "{" .. table.concat(out, ",") .. "}"
end
hl = setmetatable({ window_rule = function(rule) print(text(rule)) end }, { __index = function() return anything end })
require("default.hypr.helpers")
for index = 2, #arg do require("default.hypr.apps." .. arg[index]) end
for _, app in ipairs(o.own_size_apps) do print(text({ own_size = app })) end
"""

apps = sorted(path.stem for path in (REPO / "default/hypr/apps").glob("*.lua"))
run = subprocess.run(["lua", "-", str(REPO), *apps], input=DUMP, capture_output=True, text=True)
assert run.returncode == 0, run.stderr
lines = [json.loads(line) for line in run.stdout.splitlines()]
rules = [line for line in lines if "own_size" not in line]
own_sizes = [line["own_size"] for line in lines if "own_size" in line]


def matches(pattern, value):
    wanted = not pattern.startswith("negative:")
    return bool(re.fullmatch(pattern.removeprefix("negative:"), value)) == wanted


def opened(cls, title):
    """The rules' effects on the window, and its tags."""
    tags, effects = set(), {}
    window = {"class": cls, "title": title, "initial_class": cls, "initial_title": title}
    # Again with the tags the rules gave it: a rule may name a tag that one
    # further down gives.
    for _ in range(3):
        effects = {}
        for rule in rules:
            match = rule["match"]
            if set(match) - {*window, "tag"}:
                continue  # by a state of the window, not by which window it is
            if "tag" in match and match["tag"] not in tags:
                continue
            if not all(matches(match[key], window[key]) for key in match if key != "tag"):
                continue
            tag = rule.get("tag", "")
            if tag.startswith("-"):
                tags.discard(tag[1:])
            elif tag:
                tags.add(tag.lstrip("+"))
            if rule.get("tile"):
                effects["float"] = False
            effects.update({key: value for key, value in rule.items() if key not in ("match", "tag", "tile")})
    return effects, tags


def kind(cls, title):
    effects, _ = opened(cls, title)
    return "pinned" if effects.get("pin") else "floats" if effects.get("float") else "tiles"


failed = 0


def eq(got, want, what):
    global failed
    if got != want:
        failed += 1
        print(f"FAIL {what}: got {got!r}, want {want!r}")


for cls, title, want in [
    # Kept open and switched to.
    ("foot", "foot", "tiles"),
    ("imv", "imv", "tiles"),
    ("karchy-shell", "Settings", "tiles"),
    ("steam", "Steam", "tiles"),
    ("brave-origin", "Brave Origin", "tiles"),
    # Dealt with and closed.
    ("steam", "Friends List", "floats"),
    ("steam", "Steam Settings", "floats"),
    ("steam", "Special Offers", "floats"),
    ("steam", "", "floats"),
    ("org.localsend.localsend_app", "LocalSend", "floats"),
    ("localsend", "LocalSend", "floats"),
    ("omacalc", "Calculator", "floats"),
    ("org.karchy.terminal", "Karchy", "floats"),
    ("org.karchy.about", "About", "floats"),
    ("org.karchy.btop", "foot", "floats"),
    ("TUI.float", "foot", "floats"),
    ("xdg-desktop-portal-gtk", "Open File", "floats"),
    ("brave-neverssl.com__-Default", "neverssl.com", "floats"),
    # A game is Steam's, not a window of Steam.
    ("steam_app_1", "A game", "tiles"),
    ("brave-origin", "Picture-in-picture", "pinned"),
    # Task manager is a window like the others; its summary view stays in front.
    ("karchy-shell", "Task manager", "tiles"),
    ("karchy-shell", "Task manager summary", "pinned"),
]:
    eq(kind(cls, title), want, f"{cls} titled {title!r}")

# Google Meet's pop-out is pinned. A browser window on the same meeting has the
# browser's name after the title, and stays a window.
for cls, name in [("brave-origin", "Brave Origin"), ("brave-browser", "Brave"), ("google-chrome", "Google Chrome"),
                  ("chromium", "Chromium"), ("microsoft-edge", "Microsoft​ Edge"), ("helium", "Helium")]:
    eq("chromium-based-browser" in opened(cls, name)[1], True, f"{cls} is a Chromium-based browser")
    eq(kind(cls, "Meet - abc-defg-hij"), "pinned", f"Meet's pop-out in {name}")
    eq(kind(cls, f"Meet - abc-defg-hij - {name}"), "tiles", f"{name} on a meeting")
eq(kind("google-chrome", "Meet - abc-defg-hij - Google Chrome (Incognito)"), "tiles", "a private window on a meeting")

# On a floating workspace Steam's main window opens at the size it had.
steam = [app for app in own_sizes if matches(app["class"], "steam")]
eq([(app["title"], app["size"]) for app in steam], [("^Steam$", {"1": 1100, "2": 700})], "Steam's own size")

if failed:
    sys.exit(1)
print("window-rules ok")
