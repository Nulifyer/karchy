#!/usr/bin/env python3
"""karchy-settings-keybindings: the pure logic (keys, resolving the record
into rows, the rules a change writes, the generated Lua), and, where a lua
interpreter is installed, karchy's real Lua layer under a stand-in Hyprland:
what it binds agrees with what the command resolves and predicts.

Run: python3 tests/keybindings.py [repository]
"""
import importlib.machinery
import importlib.util
import json
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

REPO = Path(sys.argv[1] if len(sys.argv) > 1 else Path(__file__).resolve().parent.parent)
sys.dont_write_bytecode = True
loader = importlib.machinery.SourceFileLoader("kb", str(REPO / "bin/karchy-settings-keybindings"))
kb = importlib.util.module_from_spec(importlib.util.spec_from_loader("kb", loader))
loader.exec_module(kb)

checks = 0


def eq(got, want, what=""):
    global checks
    checks += 1
    assert got == want, f"{what}\n  got:  {got!r}\n  want: {want!r}"


def refused(call, containing):
    global checks
    checks += 1
    try:
        call()
    except kb.Refused as refusal:
        assert containing in str(refusal), f"refused with {str(refusal)!r}, wanted {containing!r}"
        return
    raise AssertionError(f"not refused: wanted {containing!r}")


def bind(keys, name, what="", layer="default", **more):
    return dict({"op": "bind", "keys": keys, "description": name, "what": what or name.lower(), "layer": layer}, **more)


DEFAULTS = [
    bind("ALT + F4", "Close window", group="Windows"),
    bind("ALT + TAB", "Focus on next window", group="Windows"),
    bind("SUPER + LEFT", "Focus on left window", group="Windows"),
    bind("SUPER + LEFT", "Snap window to the left half", group="Windows"),
    bind("SUPER + mouse:272", "Move window", group="Windows", mouse=True),
    bind("SUPER + code:10", "Switch to workspace 1", group="Workspaces and monitors"),
    bind("SUPER + code:20", "Make window narrower", group="Windows"),
    bind("SUPER + SPACE", "Menu", "menu=root", group="Shell and system"),
    bind("SUPER + ESCAPE", "Power menu", "menu=system", group="Shell and system"),
    bind("XF86PowerOff", "Power menu", "menu=system", group="Shell and system", locked=True),
    bind("SUPER + K", "Keybindings", "karchy-settings keybindings", group="Shell and system"),
    bind("SUPER + RETURN", "Terminal", "karchy-launch-terminal", group="Apps"),
    bind("SUPER + E", "File manager", "karchy-launch-files", group="Apps"),
    {"op": "bind", "keys": "switch:on:Lid Switch", "what": "karchy-system-lid-close", "layer": "default", "group": "Laptop lid", "locked": True},
    bind("CTRL + ALT + P", "Project picker", "karchy-shell shell toggle karchy.project-picker", layer="addon", owner="project-picker", group="Project picker"),
]
KEYMAP = dict(kb.FALLBACK_KEYCODES)


def rows_for(rules, user=()):
    return kb.resolve(kb.predict(DEFAULTS + list(user), rules), KEYMAP)


def row(rows, action, keys=None):
    return kb.find_row(rows, action, keys)


def change(rules, user, action, keys, from_keys=None, mode=""):
    rows, _ = rows_for(rules, user)
    target = row(rows, action, from_keys)
    numbered = kb.numbered(rules)
    return kb.unnumbered(kb.change_rules(kb.with_conflicts(numbered, rows, keys, KEYMAP, target, mode) if keys else numbered, target, keys))


# ---- keys
eq(kb.normalize("SUPER + Shift + t"), "super+shift+t")
eq(kb.normalize("shift+SUPER+T"), "super+shift+t")
eq(kb.canonical("super+shift+t"), "SUPER + SHIFT + T")
eq(kb.canonical("ctrl + alt + code:20"), "CTRL + ALT + code:20")
eq(kb.canonical("XF86AudioMute"), "XF86AudioMute")
eq(kb.identity("SUPER + code:20", KEYMAP), kb.identity("super + MINUS", KEYMAP), "a key by code and by name")
eq(kb.labels("SUPER + SHIFT + code:10", KEYMAP), ["Super", "Shift", "1"])
eq(kb.labels("SUPER + RETURN", KEYMAP), ["Super", "Enter"])
eq(kb.labels("XF86AudioRaiseVolume", KEYMAP), ["Volume up"])
eq(kb.labels("SUPER + mouse:272", KEYMAP), ["Super", "Left mouse"])
eq(kb.valid_keys("SUPER + T"), True)
eq(kb.valid_keys("SUPER + "), False)
eq(kb.valid_keys('SUPER + "); os.exit()'), False)

# ---- the defaults resolve into one row each
rows, stale = rows_for([])
eq(len(rows), len(DEFAULTS) - 1, "the lid switch is no row")
eq(stale, [])
eq([r["conflicts"] for r in rows if r["conflicts"]], [], "karchy's own pair on Super+Left is no conflict")
eq(row(rows, "Terminal")["state"], "default")
eq(row(rows, "Terminal")["source"], "karchy")
eq(row(rows, "Project picker")["source"], "Project picker")
eq(row(rows, "Project picker")["layer"], "addon")
eq(kb.source_label({"layer": "addon", "owner": "50-karchy-project-picker"}), "Project picker", "the file as the package installs it")
eq(bool(row(rows, "Move window")["readOnly"]), True, "mouse bindings are shown, not edited")
eq(row(rows, "Switch to workspace 1")["labels"], ["Super", "1"])
refused(lambda: row(rows, "Power menu"), "Say which keys")
eq(row(rows, "Power menu", "XF86PowerOff")["keys"], "XF86PowerOff")
refused(lambda: row(rows, "No such thing"), "No action is called")

# ---- changing a default: the old keys unbound, the new ones bound (as VS Code writes it)
rules = change([], [], "Terminal", "super + t")
eq(rules, [{"unbind": "SUPER + RETURN", "action": "Terminal"}, {"bind": "SUPER + T", "action": "Terminal", "replaces": "SUPER + RETURN"}])
rows, _ = rows_for(rules)
terminal = row(rows, "Terminal")
eq((terminal["keys"], terminal["state"], terminal["source"], terminal["defaultKeys"]), ("SUPER + T", "changed", "Settings", "SUPER + RETURN"))
eq([(l["source"], l["keys"], l["state"]) for l in terminal["chain"]], [("karchy", "SUPER + RETURN", "replaced"), ("Settings", "SUPER + T", "wins")])
eq(terminal["chain"][0]["by"], "Settings")
eq(len(rows), len(DEFAULTS) - 1, "a changed binding is still one row")
# changing it again rewrites the same two rules, it doesn't pile up
rules = change(rules, [], "Terminal", "SUPER + SHIFT + RETURN")
eq(rules, [{"unbind": "SUPER + RETURN", "action": "Terminal"}, {"bind": "SUPER + SHIFT + RETURN", "action": "Terminal", "replaces": "SUPER + RETURN"}])
# the default's keys again is a reset: no rules left
eq(change(rules, [], "Terminal", "SUPER + RETURN"), [])
# reset deletes the person's rules rather than adding any
rows, _ = rows_for(rules)
eq(kb.unnumbered(kb.rules_without_row(kb.numbered(rules), row(rows, "Terminal"))), [])

# ---- removing, then binding again
rules = change([], [], "File manager", "")
eq(rules, [{"unbind": "SUPER + E", "action": "File manager"}])
rows, _ = rows_for(rules)
files = row(rows, "File manager")
eq((files["keys"], files["state"], files["labels"]), ("", "removed", []))
eq([(l["keys"], l["state"], l["by"]) for l in files["chain"]], [("SUPER + E", "removed", "Settings")])
rules = change(rules, [], "File manager", "SUPER + SHIFT + E")
eq(rules, [{"unbind": "SUPER + E", "action": "File manager"}, {"bind": "SUPER + SHIFT + E", "action": "File manager", "replaces": "SUPER + E"}])

# ---- one action off a key two actions share: the other stays
rules = change([], [], "Snap window to the left half", "")
rows, _ = rows_for(rules)
eq(row(rows, "Focus on left window")["keys"], "SUPER + LEFT")
eq(row(rows, "Snap window to the left half")["state"], "removed")

# ---- bindings of the person's own
custom = [{"bind": "SUPER + SHIFT + R", "description": "SSH", "command": "footclient ssh my-server"}]
rows, _ = rows_for(custom)
ssh = row(rows, "SSH")
eq((ssh["state"], ssh["custom"], ssh["group"], ssh["source"], ssh["what"]), ("added", True, "Your own", "Settings", "footclient ssh my-server"))
eq(change(custom, [], "SSH", "SUPER + CTRL + R"), [{"bind": "SUPER + CTRL + R", "description": "SSH", "command": "footclient ssh my-server"}], "edited in place")
eq(change(custom, [], "SSH", ""), [], "removed by deleting its rule")
# one more binding for an existing action is a row of its own
extra = [{"bind": "SUPER + SHIFT + SPACE", "action": "Menu"}]
rows, _ = rows_for(extra)
eq(sorted(r["keys"] for r in rows if r["action"] == "Menu"), ["SUPER + SHIFT + SPACE", "SUPER + SPACE"])
eq(row(rows, "Menu", "SUPER + SHIFT + SPACE")["state"], "added")

# ---- conflicts are found against the resolved set, by physical key
rows, _ = rows_for([])
eq([r["action"] for r in kb.conflicts_for(rows, "SUPER + e", KEYMAP)], ["File manager"])
eq([r["action"] for r in kb.conflicts_for(rows, "SUPER + minus", KEYMAP)], ["Make window narrower"], "minus is code:20")
refused(lambda: change([], [], "Terminal", "SUPER + E"), "also bound to \"File manager\"")
rules = change([], [], "Terminal", "SUPER + E", mode="replace")
eq(rules, [{"unbind": "SUPER + E", "action": "File manager", "takenBy": "Terminal", "takenKeys": "SUPER + E"}, {"unbind": "SUPER + RETURN", "action": "Terminal"}, {"bind": "SUPER + E", "action": "Terminal", "replaces": "SUPER + RETURN"}])
rows, _ = rows_for(rules)
eq((row(rows, "Terminal")["keys"], row(rows, "File manager")["state"], row(rows, "Terminal")["conflicts"]), ("SUPER + E", "removed", []))
# resetting the action that took the keys gives them back
numbered = kb.numbered(rules)
eq(kb.unnumbered(kb.given_back(numbered, kb.rules_without_row(numbered, row(rows, "Terminal")), "Terminal")), [], "reset after Replace gives File manager its keys back")
# a reset of another action leaves the record alone
other = kb.numbered(rules)
eq(len(kb.given_back(other, other, "Menu")), 3)
rules = change([], [], "Terminal", "SUPER + E", mode="keep")
rows, _ = rows_for(rules)
eq((row(rows, "Terminal")["conflicts"], row(rows, "File manager")["conflicts"]), (["File manager"], ["Terminal"]), "keeping both shows on both rows")
# replacing takes a changed binding's rules out, and a rule edited in the same step is still found
both = custom + change([], [], "Terminal", "SUPER + T")
rules = change(both, [], "SSH", "SUPER + T", mode="replace")
eq(rules, [{"bind": "SUPER + T", "description": "SSH", "command": "footclient ssh my-server"}, {"unbind": "SUPER + RETURN", "action": "Terminal"}])

# ---- never without the menu, a terminal or this page
rows, _ = rows_for([])
for action, label in (("Menu", "the menu"), ("Terminal", "a terminal"), ("Keybindings", "Settings › Keybindings")):
    after, _ = rows_for(change([], [], action, ""))
    refused(lambda: kb.check_essentials(rows, after), "no key for " + label)
after, _ = rows_for(change(extra, [], "Menu", "", "SUPER + SPACE"))
kb.check_essentials(rows_for(extra)[0], after)  # another binding for the menu remains: allowed
after, _ = rows_for(change([], [], "Terminal", "SUPER + T"))
kb.check_essentials(rows, after)  # moved, not removed

# ---- the person's own bindings.lua wins, and shows as read-only
USER = "/home/someone/.config/hypr/bindings.lua"
mine = [
    {"op": "unbind", "keys": "SUPER + E", "layer": "user", "owner": USER},
    bind("SUPER + E", "File manager", "karchy-launch-files ~/Projects", layer="user", owner=USER),
    bind("SUPER + SHIFT + R", "SSH", "footclient ssh my-server", layer="user", owner=USER),
]
rows, _ = rows_for([], mine)
files = row(rows, "File manager")
eq((files["layer"], files["source"], files["state"], files["what"]), ("user", "your bindings.lua", "changed", "karchy-launch-files ~/Projects"))
eq([(l["source"], l["state"]) for l in files["chain"]], [("karchy", "replaced"), ("your bindings.lua", "wins")])
eq("which wins" in files["readOnly"], True)
eq((row(rows, "SSH")["state"], row(rows, "SSH")["group"]), ("yours", "Your own"))
refused(lambda: change([], mine, "File manager", "SUPER + F"), "can't be changed here")
# all four layers on one action: the add-on's default, a Settings change, and bindings.lua on top
four = [
    {"op": "unbind", "keys": "CTRL + ALT + O", "layer": "user", "owner": USER},
    bind("SUPER + P", "Project picker", "karchy-shell shell toggle karchy.project-picker", layer="user", owner=USER),
]
rules = change([], [], "Project picker", "CTRL + ALT + O")
rows, _ = rows_for(rules, four)
picker = row(rows, "Project picker")
eq([(l["source"], l["keys"], l["state"]) for l in picker["chain"]],
   [("Project picker", "CTRL + ALT + P", "replaced"), ("Settings", "CTRL + ALT + O", "replaced"), ("your bindings.lua", "SUPER + P", "wins")])
eq([l.get("by") for l in picker["chain"]], ["Settings", "your bindings.lua", None])
eq((picker["keys"], picker["layer"], picker["group"]), ("SUPER + P", "user", "Project picker"))
# their rebind of a default keeps the default's history, even with a Settings binding on the same keys;
# that Settings binding stays a row (removed), so its rule can be deleted
echo = [{"bind": "SUPER + E", "description": "Echo", "command": "true"}]
rows, _ = rows_for(echo, mine)
eq([(l["source"], l["state"]) for l in row(rows, "File manager")["chain"]], [("karchy", "replaced"), ("your bindings.lua", "wins")])
eq((row(rows, "File manager")["group"], row(rows, "Echo")["state"], row(rows, "Echo")["readOnly"], row(rows, "Echo")["firstKeys"]), ("Apps", "removed", "", "SUPER + E"))
eq(row(rows, "Echo")["chain"][0]["by"], "your bindings.lua")
eq(change(echo, mine, "Echo", "", "SUPER + E"), [])
# a default the person's file unbinds, with nothing in its place
rows, _ = rows_for([], [{"op": "unbind", "keys": "SUPER + K", "layer": "user", "owner": USER}])
eq((row(rows, "Keybindings")["state"], row(rows, "Keybindings")["chain"][0]["by"]), ("removed", "your bindings.lua"))

# ---- a rule whose action is gone does nothing and is reported
gone = [{"unbind": "SUPER + J", "action": "Gone"}, {"bind": "SUPER + J", "action": "Gone", "replaces": "SUPER + G"}]
rows, stale = rows_for(gone)
eq(([s["rule"] for s in stale], len(rows)), ([1, 2], len(DEFAULTS) - 1))

# ---- the generated Lua: nothing in a name or a command can end a string
tricky = [{"bind": "SUPER + X", "description": 'Say "hi"\\ é', "command": 'printf "a\\nb"; echo \']]\'\n'}]
lua = kb.generate_lua(tricky)
eq('command = "printf \\"a\\\\nb\\"; echo \']]\'\\010"' in lua, True, lua)
eq('description = "Say \\"hi\\"\\\\ \\195\\169"' in lua, True, lua)
eq(kb.generate_lua([]).count("{ "), 0)

# ---- keybindings.json: a broken file is reported, never overwritten; junk rules are dropped
with tempfile.TemporaryDirectory() as tmp:
    path = Path(tmp) / "keybindings.json"
    path.write_text("{ not json")
    eq((kb.read_rules(path)[0], "not valid JSON" in kb.read_rules(path)[1]), ([], True))
    path.write_text(json.dumps({"version": 1, "rules": [{"bind": "SUPER + T", "action": "Terminal", "extra": 1}, {"bind": 'x"); os.exit()', "action": "A"}, "junk", {"unbind": "SUPER + E"}]}))
    eq(kb.read_rules(path), ([{"bind": "SUPER + T", "action": "Terminal"}, {"unbind": "SUPER + E"}], ""))
    eq(kb.read_rules(Path(tmp) / "missing.json"), ([], ""))

# ---- the migration that moved Next and Previous workspace off Super+Tab (D-316)
with tempfile.TemporaryDirectory() as tmp:
    tmp = Path(tmp)
    stubs = tmp / "bin"
    stubs.mkdir()
    (stubs / "karchy-settings-keybindings").symlink_to(REPO / "bin/karchy-settings-keybindings")
    # a stand-in Hyprland: never the live session's
    (stubs / "hyprctl").write_text("#!/bin/bash\nexit 0\n")
    (stubs / "karchy-restart-hyprctl").write_text(f"#!/bin/bash\necho reloaded >>{tmp}/reloads\n")
    for stub in ("hyprctl", "karchy-restart-hyprctl"):
        (stubs / stub).chmod(0o755)
    env = {key: value for key, value in os.environ.items() if key != "HYPRLAND_INSTANCE_SIGNATURE"}
    env.update(HOME=str(tmp), XDG_CONFIG_HOME=str(tmp / "config"), XDG_STATE_HOME=str(tmp / "state"),
               PATH=f"{stubs}:{env.get('PATH', '/usr/bin')}")
    config = tmp / "config/karchy/keybindings.json"
    generated = tmp / "state/karchy/hypr/keybindings.lua"
    migration = REPO / "migrations/user/1796354587-overview-keys.sh"

    def migrate(rules):
        config.parent.mkdir(parents=True, exist_ok=True)
        if rules is None:
            config.unlink(missing_ok=True)
        else:
            config.write_text(json.dumps({"rules": rules}))
        generated.unlink(missing_ok=True)
        (tmp / "reloads").unlink(missing_ok=True)
        out = subprocess.run(["bash", "-e", str(migration)], env=env, capture_output=True, text=True)
        eq((out.returncode, out.stderr), (0, ""), "the migration runs")
        reloads = (tmp / "reloads").read_text().count("reloaded") if (tmp / "reloads").exists() else 0
        rules = json.loads(config.read_text())["rules"] if config.exists() else None
        return rules, reloads

    other = {"bind": "SUPER + N", "action": "Notifications"}
    # a removal moves to the new keys; a move replaces the new keys; others stay
    rules, reloads = migrate([
        {"unbind": "SUPER + TAB", "action": "Next workspace"},
        {"unbind": "SUPER + SHIFT + TAB", "action": "Previous workspace"},
        {"bind": "SUPER + PERIOD", "action": "Previous workspace", "replaces": "SUPER + SHIFT + TAB"},
        other,
    ])
    eq(rules, [
        {"unbind": "SUPER + CTRL + RIGHT", "action": "Next workspace"},
        {"unbind": "SUPER + CTRL + LEFT", "action": "Previous workspace"},
        {"bind": "SUPER + PERIOD", "action": "Previous workspace", "replaces": "SUPER + CTRL + LEFT"},
        other,
    ])

    eq(reloads, 1, "Hyprland reloads after a change")
    lua = generated.read_text()
    eq(("SUPER + CTRL + RIGHT" in lua, "SUPER + TAB" in lua), (True, False), "the generated Lua is written again")
    # running it again changes nothing (the new keys are not the old ones)
    config.write_text(json.dumps({"rules": rules}))
    again, reloads = migrate(rules)
    eq((again, reloads), (rules, 0), "idempotent")
    # Super+Tab given to another action took it from Next workspace: now from the overview
    rules, _ = migrate([
        {"unbind": "SUPER + TAB", "action": "Next workspace", "takenBy": "Menu", "takenKeys": "SUPER + TAB"},
        {"bind": "SUPER + TAB", "action": "Menu", "replaces": "SUPER + SPACE"},
        {"unbind": "SUPER + SHIFT + TAB", "action": "Previous workspace", "takenBy": "Menu", "takenKeys": "SUPER + SHIFT + TAB"},
        {"bind": "SUPER + SHIFT + TAB", "action": "Menu"},
    ])
    eq(rules, [
        {"unbind": "SUPER + TAB", "action": "Workspace overview", "takenBy": "Menu", "takenKeys": "SUPER + TAB"},
        {"bind": "SUPER + TAB", "action": "Menu", "replaces": "SUPER + SPACE"},
        {"bind": "SUPER + SHIFT + TAB", "action": "Menu"},
    ])
    # Super+Tab freed and bound to a command of the person's own stays theirs
    rules, _ = migrate([
        {"unbind": "SUPER + TAB", "action": "Next workspace"},
        {"bind": "SUPER + TAB", "description": "Mine", "command": "foot"},
    ])
    eq(rules, [
        {"unbind": "SUPER + CTRL + RIGHT", "action": "Next workspace"},
        {"bind": "SUPER + TAB", "description": "Mine", "command": "foot"},
        {"unbind": "SUPER + TAB", "action": "Workspace overview"},
    ])
    again, _ = migrate(rules)
    eq(again, rules, "idempotent")
    # moved by hand to the keys that are now the default: the default again
    rules, _ = migrate([
        {"unbind": "SUPER + TAB", "action": "Next workspace"},
        {"bind": "SUPER + CTRL + RIGHT", "action": "Next workspace", "replaces": "SUPER + TAB"},
        other,
    ])
    eq(rules, [other])
    # the same keys written another way are still the old keys
    rules, _ = migrate([{"unbind": "tab + super", "action": "Next workspace"}])
    eq(rules, [{"unbind": "SUPER + CTRL + RIGHT", "action": "Next workspace"}])
    # the only change gone: no file, as Settings leaves it
    rules, reloads = migrate([{"unbind": "SUPER + SHIFT + TAB", "action": "Previous workspace", "takenBy": "Menu"}])
    eq((rules, generated.exists(), reloads), (None, False, 1))
    # nothing saved, or a file that doesn't parse: left alone
    eq(migrate(None), (None, 0))
    config.write_text("{ broken")
    out = subprocess.run(["bash", "-e", str(migration)], env=env, capture_output=True, text=True)
    eq((out.returncode, config.read_text()), (0, "{ broken"), "a broken file is left for the person")

# ---- karchy's real Lua layer under a stand-in Hyprland
lua_bin = shutil.which("lua")
if lua_bin:
    def run_layers(rules, user_lua, break_settings=False):
        with tempfile.TemporaryDirectory() as tmp:
            home = Path(tmp) / "home"
            (home / ".config/hypr").mkdir(parents=True)
            (home / ".config/hypr/bindings.lua").write_text(user_lua)
            state = home / ".local/state/karchy/hypr"
            state.mkdir(parents=True)
            if rules or break_settings:
                (state / "keybindings.lua").write_text("this is not lua(" if break_settings else kb.generate_lua(rules))
            run = Path(tmp) / "run"
            run.mkdir()
            env = dict(os.environ, KARCHY_PATH=str(REPO), HOME=str(home), XDG_STATE_HOME=str(home / ".local/state"), XDG_RUNTIME_DIR=str(run))
            out = subprocess.run([lua_bin, str(REPO / "tests/keybindings-layers.lua")], env=env, capture_output=True, text=True)
            assert out.returncode == 0, out.stderr
            live = sorted(tuple(line.split("\t")) for line in out.stdout.splitlines())
            return json.loads((run / "karchy-keybindings.json").read_text()), live

    def bound(rows):
        return sorted((kb.normalize(r["keys"]), r["action"]) for r in rows if r["keys"])

    def with_lid(rows, live):
        # the lid switches, Caps Lock and Num Lock are bound but are no rows
        return sorted(rows + [pair for pair in live if pair[0].startswith("switch:") or pair[0] in ("caps_lock", "num_lock")])

    trace, live = run_layers([], "")
    eq(trace["errors"], [])
    rows, _ = kb.resolve(trace["events"], KEYMAP)
    eq(with_lid(bound(rows), live), [pair for pair in live], "the defaults: every bound key is a row")
    eq({e["layer"] for e in trace["events"]}, {"default"})
    eq({r["group"] for r in rows} >= {"Windows", "Workspaces and monitors", "Shell and system", "Apps", "Capture", "Hardware keys", "Clipboard"}, True)
    eq(row(rows, "Terminal")["what"], "karchy-launch-terminal")
    eq(row(rows, "Menu")["what"], "menu=root")
    eq(kb.essential_bindings(rows), {"menu": 1, "terminal": 1, "keybindings": 1}, "the defaults bind all three essentials")

    rules = [
        {"unbind": "SUPER + RETURN", "action": "Terminal"}, {"bind": "SUPER + T", "action": "Terminal", "replaces": "SUPER + RETURN"},
        {"unbind": "SUPER + T", "action": "Toggle window floating/tiling"},
        {"unbind": "SUPER + LEFT", "action": "Snap window to the left half"},
        {"bind": "SUPER + SHIFT + R", "description": 'Say "hi"', "command": 'notify-send "hi\\there"'},
        {"unbind": "SUPER + J", "action": "Gone"},
    ]
    user_lua = 'o.rebind("SUPER + E", "File manager", "karchy-launch-files ~/Projects")\nhl.unbind("SUPER + K")\no.bind("SUPER + SHIFT + K", "Keybindings", "karchy-settings keybindings")\nhl.bind("SUPER + F9", hl.dsp.exec_cmd("true"), { description = "Raw bind" })\n'
    trace, live = run_layers(rules, user_lua)
    eq(trace["errors"], [])
    rows, stale = kb.resolve(trace["events"], KEYMAP)
    eq(with_lid(bound(rows), live), live, "after Settings rules and a bindings.lua: the rows are what is bound")
    eq([s["rule"] for s in stale], [6])
    eq([(l["source"], l["keys"], l["state"]) for l in row(rows, "Terminal")["chain"]], [("karchy", "SUPER + RETURN", "replaced"), ("Settings", "SUPER + T", "wins")])
    eq(row(rows, "Focus on left window")["keys"], "SUPER + LEFT", "the other action on Super+Left stays bound")
    eq(("super+left", "Focus on left window") in live and ("super+left", "Snap window to the left half") not in live, True)
    eq([(l["source"], l["state"]) for l in row(rows, "File manager")["chain"]], [("karchy", "replaced"), ("your bindings.lua", "wins")])
    eq([(l["source"], l["keys"], l["state"]) for l in row(rows, "Keybindings")["chain"]], [("karchy", "SUPER + K", "replaced"), ("your bindings.lua", "SUPER + SHIFT + K", "wins")])
    eq((row(rows, "Raw bind")["layer"], row(rows, 'Say "hi"')["what"]), ("user", 'notify-send "hi\\there"'))
    # the command's prediction is what the Lua layer did
    strip = lambda rs: [{k: v for k, v in r.items() if k != "_entries"} for r in rs]
    base, _ = run_layers([], user_lua)
    predicted, predicted_stale = kb.resolve(kb.predict(base["events"], rules), KEYMAP)
    eq(strip(predicted), strip(rows), "predict() agrees with karchy/hypr/keys.lua")
    eq(predicted_stale, stale)

    # The monitor actions moved from Super+Shift+Ctrl to Super+Shift and the
    # arrows (D-311): the migration points saved changes at the new keys, so
    # a moved action is only where it was moved to, one taken off its keys
    # stays off, and freeing the old keys for another action is dropped.
    with tempfile.TemporaryDirectory() as tmp:
        home = Path(tmp) / "home"
        (home / ".config/karchy").mkdir(parents=True)
        (Path(tmp) / "bin").mkdir()
        (Path(tmp) / "bin/karchy-settings-keybindings").symlink_to(REPO / "bin/karchy-settings-keybindings")
        saved = home / ".config/karchy/keybindings.json"
        saved.write_text(json.dumps({"version": 1, "rules": [
            {"unbind": "SUPER + SHIFT + CTRL + LEFT", "action": "Move window to left monitor"},
            {"bind": "SUPER + ALT + LEFT", "action": "Move window to left monitor", "replaces": "SUPER + SHIFT + CTRL + LEFT"},
            {"unbind": "SUPER + CTRL + SHIFT + Up", "action": "Move window to up monitor"},
            {"unbind": "SUPER + SHIFT + CTRL + RIGHT", "action": "Move window to right monitor", "takenBy": "Mine", "takenKeys": "SUPER + SHIFT + CTRL + RIGHT"},
            {"bind": "SUPER + SHIFT + CTRL + RIGHT", "description": "Mine", "command": "true"},
        ]}))
        env = {k: v for k, v in os.environ.items() if not k.startswith("XDG_")}
        env.update(HOME=str(home), PATH=f"{tmp}/bin:{os.environ['PATH']}")
        migration = REPO / "migrations/user/1796352880-monitor-keys-moved.sh"
        for _ in range(2):
            out = subprocess.run(["bash", str(migration)], env=env, capture_output=True, text=True)
            eq(out.returncode, 0, out.stderr)
        migrated, error = kb.read_rules(saved)
        eq(error, "")
        eq((home / ".local/state/karchy/hypr/keybindings.lua").read_text(), kb.generate_lua(migrated), "the generated Lua follows")
    trace, live = run_layers(migrated, "")
    rows, stale = kb.resolve(trace["events"], KEYMAP)
    eq(stale, [], "every migrated rule applies")
    eq(sorted(k for k, a in live if a == "Move window to left monitor"), ["super+alt+left"], "a moved action is only on its new keys")
    eq([k for k, a in live if a == "Move window to up monitor"], [], "one taken off its keys stays off")
    eq(sorted(a for k, a in live if k == "super+shift+left"), ["Swap window to the left"], "and the swap on the same key stays")
    eq(sorted(a for k, a in live if k == "super+shift+right"), ["Move window to right monitor", "Swap window to the right"], "keys freed for another action leave the default where it now is")
    eq(sorted(a for k, a in live if k == "super+ctrl+shift+right"), ["Mine"])

    # a generated file that doesn't load costs the changes, not the defaults
    trace, live = run_layers([], "", break_settings=True)
    eq(len(trace["errors"]), 1)
    eq("could not be loaded" in trace["errors"][0], True)
    rows, _ = kb.resolve(trace["events"], KEYMAP)
    eq(kb.essential_bindings(rows), {"menu": 1, "terminal": 1, "keybindings": 1})
else:
    print("keybindings: no lua interpreter, the Lua layer was not run")

print(f"keybindings: {checks} checks passed")
