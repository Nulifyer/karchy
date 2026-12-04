# The four "Move window to … monitor" actions moved from Super+Shift+Ctrl and
# the arrows to Super+Shift and the arrows, which they share with the swap
# actions (D-311). A change made in Settings › Keybindings names the keys it
# changed, so one that took such an action off its old keys, or moved it from
# them, now names the new ones and keeps doing what it did. One that only
# freed the old keys for another action is dropped: they are free now.
config=${XDG_CONFIG_HOME:-$HOME/.config}/karchy/keybindings.json
[[ -f $config ]] && grep -q 'monitor' "$config" || exit 0
command=$(command -v karchy-settings-keybindings) || exit 0

python3 -I - "$command" <<'PYTHON'
import runpy
import sys

kb = runpy.run_path(sys.argv[1], run_name="karchy_settings_keybindings")
moved = {
    "Move window to left monitor": "LEFT",
    "Move window to right monitor": "RIGHT",
    "Move window to up monitor": "UP",
    "Move window to down monitor": "DOWN",
}
rules, error = kb["read_rules"]()
if error:
    sys.exit(0)

kept, changed = [], False
for rule in rules:
    key = moved.get(rule.get("action"))
    old = key and kb["normalize"]("SUPER + CTRL + SHIFT + " + key)
    if key and "unbind" in rule and kb["normalize"](rule["unbind"]) == old:
        changed = True
        if rule.get("takenBy"):
            continue
        rule["unbind"] = "SUPER + SHIFT + " + key
    if key and "replaces" in rule and kb["normalize"](rule["replaces"]) == old:
        changed = True
        rule["replaces"] = "SUPER + SHIFT + " + key
    kept.append(rule)

if changed:
    kb["save"](kept)
PYTHON
