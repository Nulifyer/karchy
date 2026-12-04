# Super+Tab opens the workspace overview, and "Next workspace" and "Previous
# workspace" moved from Super+Tab and Super+Shift+Tab to Super+Ctrl+Right and
# Super+Ctrl+Left (D-316). A change saved in Settings › Keybindings
# (~/.config/karchy/keybindings.json) that names the old keys for those two
# actions is moved with them, so it keeps meaning what it meant:
#   - a removal ({"unbind": old, "action": A}) removes A from its new keys;
#   - a move (that removal and {"bind": X, "action": A, "replaces": old})
#     replaces the new keys; a move to the new keys themselves is no change
#     left, and both rules go, as Settings drops a change back to the default;
#   - Super+Tab given to another action with Replace (an unbind with
#     "takenBy") now takes it from the overview, as it took it from Next
#     workspace; Super+Shift+Tab has no default left, so that rule goes;
#   - Super+Tab freed of Next workspace and bound to something of the
#     person's own stays theirs: the overview is taken off it.
# Then the generated Lua is written again and Hyprland reloads, as Settings
# does after a change.
config=${XDG_CONFIG_HOME:-$HOME/.config}/karchy/keybindings.json
[[ -f $config ]] || exit 0
tool=$(command -v karchy-settings-keybindings) || exit 0

changed=$(python3 - "$tool" <<'EOF'
import importlib.machinery, importlib.util, json, sys

loader = importlib.machinery.SourceFileLoader("karchy_keybindings", sys.argv[1])
spec = importlib.util.spec_from_loader(loader.name, loader)
kb = importlib.util.module_from_spec(spec)
loader.exec_module(kb)

try:
    data = json.loads(kb.CONFIG.read_text())
except (OSError, ValueError):
    sys.exit(0)  # a file that doesn't parse is left for the person to fix
rules = data.get("rules") if isinstance(data, dict) else None
if not isinstance(rules, list):
    sys.exit(0)

MOVED = {
    "Next workspace": (kb.normalize("SUPER + TAB"), "SUPER + CTRL + RIGHT"),
    "Previous workspace": (kb.normalize("SUPER + SHIFT + TAB"), "SUPER + CTRL + LEFT"),
}
changed = False
freed = False  # Next workspace was taken off Super+Tab
for rule in list(rules):
    if not isinstance(rule, dict) or rule.get("action") not in MOVED:
        continue
    old, new = MOVED[rule["action"]]
    if isinstance(rule.get("unbind"), str) and kb.normalize(rule["unbind"]) == old:
        freed = freed or rule["action"] == "Next workspace"
        if isinstance(rule.get("takenBy"), str):
            if rule["action"] == "Next workspace":
                rule["action"] = "Workspace overview"
            else:
                rules.remove(rule)
        else:
            rule["unbind"] = new
        changed = True
    elif isinstance(rule.get("replaces"), str) and kb.normalize(rule["replaces"]) == old:
        freed = freed or rule["action"] == "Next workspace"
        rule["replaces"] = new
        changed = True

# A move onto the new default keys is the default again.
for action, (old, new) in MOVED.items():
    new = kb.normalize(new)
    same = [rule for rule in rules if isinstance(rule, dict) and rule.get("action") == action
            and isinstance(rule.get("bind"), str) and kb.normalize(rule["bind"]) == new
            and isinstance(rule.get("replaces"), str) and kb.normalize(rule["replaces"]) == new]
    if same:
        rules[:] = [rule for rule in rules if rule not in same and not (
            isinstance(rule, dict) and rule.get("action") == action and not isinstance(rule.get("takenBy"), str)
            and isinstance(rule.get("unbind"), str) and kb.normalize(rule["unbind"]) == new)]

TAB = kb.normalize("SUPER + TAB")
def on_tab(rule, key):
    return isinstance(rule, dict) and isinstance(rule.get(key), str) and kb.normalize(rule[key]) == TAB
if freed and any(on_tab(rule, "bind") for rule in rules) \
        and not any(on_tab(rule, "unbind") and rule.get("action") == "Workspace overview" for rule in rules):
    rules.append({"unbind": "SUPER + TAB", "action": "Workspace overview"})

if changed and not rules:
    # No changes left is no file, as Settings leaves it.
    for path in (kb.CONFIG, kb.GENERATED):
        path.unlink(missing_ok=True)
    print("changed")
elif changed:
    kb.write_atomic(kb.CONFIG, json.dumps(data, indent=2, ensure_ascii=False) + "\n")
    kb.write_atomic(kb.GENERATED, kb.generate_lua(kb.read_rules()[0]))
    print("changed")
EOF
) || exit 1

if [[ $changed == "changed" ]] && command -v karchy-restart-hyprctl >/dev/null && hyprctl version >/dev/null 2>&1; then
  karchy-restart-hyprctl >/dev/null 2>&1 || true
fi
