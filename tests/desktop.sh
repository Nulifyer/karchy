#!/bin/bash
# karchy desktop, karchy window, karchy app and the --screen and --window
# forms of karchy capture screenshot (karchy-desktop, D-352), against a
# stand-in hyprctl and grim: karchy's per-monitor workspace numbers (a
# guest from an unplugged monitor's block), minimized windows and where they
# came from, karchy's own windows and agent terminals named, the special
# workspaces left out, how a <window> and an <app> are picked, what is sent
# to Hyprland, and the screenshots' grim calls.
# Usage: tests/desktop.sh [repo root]
#
# Changes nothing on the machine: a made-up home and stand-in commands.
set -uo pipefail
root=$(realpath "${1:-.}")
command -v jq >/dev/null || { echo "desktop: jq is needed"; exit 2; }
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
pass=0 failures=0
check() { if [[ $2 == "$3" ]]; then pass=$((pass + 1)); else failures=$((failures + 1)); echo "FAIL: $1: got [$2] want [$3]"; fi; }

mkdir -p "$tmp/bin" "$tmp/home" "$tmp/data/applications" "$tmp/user/applications" "$tmp/state/karchy/workspace-layouts"
export KARCHY_PATH=$root HOME=$tmp/home XDG_STATE_HOME=$tmp/state
export XDG_DATA_HOME=$tmp/user XDG_DATA_DIRS=$tmp/data KARCHY_SCREENSHOT_DIR=$tmp/shots
export PATH=$tmp/bin:$PATH LC_ALL=C
unset HYPRLAND_INSTANCE_SIGNATURE KARCHY_LANGUAGE
log=$tmp/hyprctl.log

# Two monitors: the panel owns workspaces 1-10, DP-2 11-20 and hosts 23,
# from the block of a monitor that is unplugged.
printf '0\teDP-1\tPanel\n1\tDP-2\tBig screen\n2\t\tUnplugged\n' >"$tmp/state/karchy/monitor-workspaces"
echo 'return { mode = "floating" }' >"$tmp/state/karchy/workspace-layouts/11.lua"
cat >"$tmp/monitors.json" <<'EOF'
[{"id":0,"name":"eDP-1","description":"Panel","focused":true,"width":2256,"height":1504,"scale":1.6,"activeWorkspace":{"id":2,"name":"2"}},
 {"id":1,"name":"DP-2","description":"Big screen","focused":false,"width":3840,"height":1600,"scale":1,"activeWorkspace":{"id":11,"name":"11"}}]
EOF
cat >"$tmp/workspaces.json" <<'EOF'
[{"id":2,"name":"2","monitor":"eDP-1","tiledLayout":"dwindle"},
 {"id":11,"name":"11","monitor":"DP-2","tiledLayout":"dwindle"},
 {"id":23,"name":"23","monitor":"DP-2","tiledLayout":"scrolling"},
 {"id":null,"name":"special:minimized","monitor":"eDP-1"},
 {"id":-98,"name":"special:qconsole","monitor":"eDP-1"}]
EOF
cat >"$tmp/clients.json" <<'EOF'
[{"address":"0xa1","mapped":true,"class":"firefox","initialClass":"firefox","title":"Arch Linux","initialTitle":"Mozilla Firefox","workspace":{"id":2,"name":"2"},"monitor":0,"focusHistoryID":0,"floating":false,"fullscreen":0,"pid":101,"at":[0,0],"size":[1000,900],"tags":[],"stableId":"10000001"},
 {"address":"0xa2","mapped":true,"class":"karchy-shell","initialClass":"karchy-shell","title":"Settings","initialTitle":"Settings","workspace":{"id":11,"name":"11"},"monitor":1,"focusHistoryID":1,"floating":true,"fullscreen":0,"pid":102,"at":[10,10],"size":[1100,800],"tags":[],"stableId":"10000002"},
 {"address":"0xa3","mapped":true,"class":"org.karchy.agent","initialClass":"org.karchy.agent","title":"~/Projects","initialTitle":"claude","workspace":{"id":23,"name":"23"},"monitor":1,"focusHistoryID":2,"floating":false,"fullscreen":0,"pid":103,"at":[0,0],"size":[800,600],"tags":[],"stableId":"10000003"},
 {"address":"0xa4","mapped":true,"class":"foot","initialClass":"foot","title":"htop","initialTitle":"foot","workspace":{"id":-99,"name":"special:minimized"},"monitor":0,"focusHistoryID":3,"floating":false,"fullscreen":0,"pid":104,"at":[0,0],"size":[800,600],"tags":["karchy-minimized-from-4"],"stableId":"10000004"},
 {"address":"0xa5","mapped":true,"class":"foot","initialClass":"foot","title":"console","initialTitle":"foot","workspace":{"id":-98,"name":"special:qconsole"},"monitor":0,"focusHistoryID":4,"floating":true,"fullscreen":0,"pid":105,"at":[0,0],"size":[800,300],"tags":[],"stableId":"10000005"},
 {"address":"0xa6","mapped":true,"class":"firefox","initialClass":"firefox","title":"Docs","initialTitle":"Mozilla Firefox","workspace":{"id":2,"name":"2"},"monitor":0,"focusHistoryID":5,"floating":false,"fullscreen":0,"pid":101,"at":[0,0],"size":[1000,900],"tags":[],"stableId":"10000006"}]
EOF

cat >"$tmp/bin/hyprctl" <<EOF
#!/bin/bash
words=()
for word in "\$@"; do [[ \$word == -j ]] || words+=("\$word"); done
case \${words[0]} in
  monitors) cat "$tmp/monitors.json" ;;
  workspaces) cat "$tmp/workspaces.json" ;;
  clients) cat "$tmp/clients.json" ;;
  activeworkspace) echo '{"id":2,"name":"2"}' ;;
  activewindow) echo '{"address":"0xa1","workspace":{"id":2}}' ;;
  dispatch|eval) printf '%s %s\n' "\${words[0]}" "\${words[1]}" >>"$log"; echo ok ;;
  *) exit 1 ;;
esac
EOF
cat >"$tmp/bin/grim" <<EOF
#!/bin/bash
echo "grim \$*" >>"$log"
: >"\${@: -1}"
EOF
chmod +x "$tmp/bin/hyprctl" "$tmp/bin/grim"

entry() { # entry <folder> <id> <lines>...
  local folder=$1 id=$2
  shift 2
  printf '[Desktop Entry]\nType=Application\n' >"$folder/$id.desktop"
  printf '%s\n' "$@" >>"$folder/$id.desktop"
}
entry "$tmp/data/applications" firefox 'Name=Firefox' 'Name[de]=Feuerfuchs' 'Exec=firefox %u' 'StartupWMClass=firefox'
entry "$tmp/data/applications" foot 'Name=Foot' 'Exec=foot'
entry "$tmp/data/applications" org.example.TextEditor 'Name=Text Editor' 'Exec=text-editor %F'
entry "$tmp/data/applications" org.example.TextViewer 'Name=Text Viewer' 'Exec=text-viewer %F'
entry "$tmp/data/applications" helper 'Name=Helper' 'Exec=helper' 'NoDisplay=true'
entry "$tmp/data/applications" removed 'Name=Removed' 'Exec=removed'
entry "$tmp/data/applications" needs-tool 'Name=Needs a tool' 'Exec=no-such-tool' 'TryExec=no-such-tool'
# The person's own entry hides the packaged one.
entry "$tmp/user/applications" removed 'Name=Removed' 'Hidden=true'

desktop=$root/bin/karchy-desktop
said() { "$@" 2>&1; echo "exit $?"; }
sent() { cat "$log" 2>/dev/null; : >"$log"; }

# karchy desktop
json=$("$desktop" --json)
check "desktop: the monitors" "$(jq -c '[.monitors[].name]' <<<"$json")" '["eDP-1","DP-2"]'
check "desktop: per-monitor numbers, the guest last" "$(jq -c '[.monitors[1].workspaces[] | [.workspace, .guest, .showing, .layout]]' <<<"$json")" '[[1,false,true,"floating"],[3,true,false,"scrolling"]]'
check "desktop: the panel's workspace and its windows, last used first" "$(jq -c '[.monitors[0].workspaces[] | [.workspace, [.windows[].id]]]' <<<"$json")" '[[2,["0xa1","0xa6"]]]'
check "desktop: minimized, from a workspace now empty" "$(jq -c '[.minimized[] | [.id, .monitor, .workspace]]' <<<"$json")" '[["0xa4","eDP-1",4]]'
text=$("$desktop")
check "desktop: the text" "$(sed -n '1,3p' <<<"$text")" "eDP-1  Panel  (focused)
  Workspace 2  (dwindle, showing)
    * Firefox — Arch Linux  0xa1"
check "desktop: a guest in the text" "$(grep -c 'Workspace 3  (scrolling, guest)' <<<"$text")" 1
check "desktop: an argument it doesn't take" "$(said "$desktop" --tree)" "Unknown argument \"--tree\". \`karchy desktop --help\` shows the usage.
exit 2"

# karchy window list
list=$("$desktop" window list --json)
check "window list: special workspaces left out" "$(jq -c '[.[].id]' <<<"$list")" '["0xa1","0xa2","0xa3","0xa4","0xa6"]'
check "window list: karchy's own window is named by its title" "$(jq -r '.[] | select(.id == "0xa2") | "\(.app) \(.appName) \(.monitor) \(.workspace) \(.floating)"' <<<"$list")" "karchy-shell Settings DP-2 1 true"
check "window list: an agent terminal by its first title" "$(jq -r '.[] | select(.id == "0xa3") | "\(.appName) \(.workspace) \(.guest)"' <<<"$list")" "claude 3 true"
check "window list: an app by its desktop entry" "$(jq -r '.[] | select(.id == "0xa1") | "\(.app)|\(.appName)|\(.focused)"' <<<"$list")" "firefox|Firefox|true"
check "window list --all: the drop-down terminal" "$("$desktop" window list --all --json | jq -r '.[] | select(.id == "0xa5") | "\(.workspace) \(.special)"')" "special:qconsole true"
check "window list: words" "$("$desktop" window list docs --json | jq -c '[.[].id]')" '["0xa6"]'
check "window list: the table" "$("$desktop" window list htop)" "  APP   TITLE  WHERE                       ID
  Foot  htop   minimized (from eDP-1 · 4)  0xa4"
check "window list: nothing" "$("$desktop" window list nothing)" "No windows match."

# Picking a window and acting on it
: >"$log"
"$desktop" window focus firefox
check "focus: the app's window used last" "$(sent)" 'dispatch hl.dsp.focus({ window = "address:0xa1" })'
"$desktop" window focus settings
check "focus: karchy's window by its name" "$(sent)" 'dispatch hl.dsp.focus({ window = "address:0xa2" })'
check "close: several match" "$(said "$desktop" window close firefox | head -1)" "\"firefox\" matches 2 windows. Name one by its id:"
check "close: nothing sent" "$(sent)" ""
"$desktop" window close 0xa6
check "close: by id" "$(sent)" 'dispatch hl.dsp.window.close({ window = "address:0xa6" })'
"$desktop" window move active 3 --monitor DP-2
check "move: karchy's number on the named monitor" "$(sent)" 'dispatch hl.dsp.window.move({ workspace = "13", follow = false, window = "address:0xa1" })'
"$desktop" window move docs 10
check "move: the focused monitor's tenth" "$(sent)" 'dispatch hl.dsp.window.move({ workspace = "10", follow = false, window = "address:0xa6" })'
check "move: a number past ten" "$(said "$desktop" window move active 11)" "A workspace is a number from 1 to 10.
exit 2"
"$desktop" window focus htop
check "focus: a minimized window comes back first (moved, focused, on top, untagged)" "$(grep -c 'address:0xa4' "$log")" 4
check "focus: brought to the workspace in front" "$(sent | head -1)" 'dispatch hl.dsp.window.move({ workspace = "2", window = "address:0xa4" })'
check "focus: no such window" "$(said "$desktop" window focus nothing)" "No window matches \"nothing\". \`karchy window list\` shows the open windows.
exit 1"
check "wait: a window already open" "$(said "$desktop" window wait docs --timeout 1)" "0xa6
exit 0"
check "wait: a whole number of seconds" "$(said "$desktop" window wait docs --timeout 0.5)" "A timeout is a whole number of seconds, 1 or more.
exit 2"
check "window: an action it doesn't have" "$(said "$desktop" window shake active)" "Unknown action \"shake\". \`karchy window --help\` lists them.
exit 2"

# karchy app
apps=$("$desktop" app list --json)
check "app list: listed apps by name, hidden ones left out" "$(jq -c '[.[].id]' <<<"$apps")" '["firefox","foot","org.example.TextEditor","org.example.TextViewer"]'
check "app list: the English name" "$(jq -r '.[0].name' <<<"$apps")" "Firefox"
check "app list: running, with its windows" "$(jq -c '.[] | select(.id == "firefox") | [.running, .windows]' <<<"$apps")" '[true,["0xa1","0xa6"]]'
check "app list --all: NoDisplay too" "$("$desktop" app list --all --json | jq -r '[.[].id] | index("helper") != null')" "true"
check "app open: words that match two" "$(said "$desktop" app open text)" "\"text\" matches 2 apps. Name one by its id:
  Text Editor  (org.example.TextEditor)
  Text Viewer  (org.example.TextViewer)
exit 1"
check "app open: no such app" "$(said "$desktop" app open zoom)" "No app matches \"zoom\". \`karchy app list\` shows the installed apps.
exit 1"
check "app open: a hidden entry isn't opened" "$(said "$desktop" app open removed | tail -1)" "exit 1"
: >"$log"
touch "$tmp/notes.txt"
(cd "$tmp" && "$desktop" app open "text editor" notes.txt)
check "app open: through Hyprland, a relative file made whole" "$(sent)" "eval hl.exec_cmd(\"uwsm-app -- org.example.TextEditor.desktop $tmp/notes.txt\")"
"$desktop" app open firefox.desktop https://archlinux.org --workspace 2 --monitor DP-2
check "app open: on a workspace without going there" "$(sent)" 'eval hl.exec_cmd("uwsm-app -- firefox.desktop https://archlinux.org", { workspace = "12 silent" })'
classes() {
  python3 -c 'import importlib.machinery, sys
m = importlib.machinery.SourceFileLoader("desktop", sys.argv[1]).load_module()
print(" ".join(sorted(m.app_classes({"id": sys.argv[2], "wmClass": "", "program": sys.argv[3]}))))' "$desktop" "$@"
}
check "app open: karchy's own window is the shell's, so it goes to the workspace" "$(classes karchy-files karchy-files)" "karchy-files karchy-shell"
check "app open: another app's window isn't taken for the shell's" "$(classes org.example.TextEditor gnome-text-editor)" "gnome-text-editor org.example.texteditor texteditor"

# Screenshots
"$root/bin/karchy-capture-screenshot" --screen DP-2 "$tmp/screen.png" >/dev/null
check "screenshot: a screen" "$(sent)" "grim -o DP-2 $tmp/screen.png"
"$root/bin/karchy-capture-screenshot" --monitor DP-2 "$tmp/monitor.png" >/dev/null
check "screenshot: a monitor, as the other commands say it" "$(sent)" "grim -o DP-2 $tmp/monitor.png"
shot=$("$root/bin/karchy-capture-screenshot" --window settings)
check "screenshot: a window, into the screenshots folder" "$(sent)" "grim -T 10000002 $shot"
check "screenshot: the file named after the app" "$([[ $shot == "$tmp/shots/screenshot-"*"-karchy-shell.png" && -f $shot ]] && echo yes)" "yes"
"$desktop" window screenshot htop "$tmp/min.png" >/dev/null
check "screenshot: a minimized window" "$(sent)" "grim -T 10000004 $tmp/min.png"
"$root/bin/karchy-capture-screenshot" --screen all "$tmp/all.png" >/dev/null
check "screenshot: every screen" "$(sent)" "grim $tmp/all.png"
"$root/bin/karchy-capture-screenshot" --screen >/dev/null
check "screenshot: the focused screen" "$(sent | cut -d' ' -f1-3)" "grim -o eDP-1"
check "screenshot: no monitor of that name" "$(said "$desktop" shot --screen HDMI-9)" "No monitor \"HDMI-9\". Monitors: eDP-1, DP-2
exit 1"

echo "desktop: $pass passed, $failures failed"
((failures == 0))
