#!/bin/bash
# karchy's themes for other computers (packaging/share-themes):
#  - the build renders every theme for every app with no colour left
#    unfilled, and its VS Code extension holds every theme
#  - karchy-themes.sh, in a made-up home with configs of its own: each app
#    gets its theme and keeps its own settings, a second run changes nothing,
#    another theme replaces only the theme, fewer apps takes it out of the
#    others, and remove gives the home back exactly as it was
#  - its prompts take a theme and apps by number, through a terminal, even
#    with the script itself coming through a pipe
#  - in a terminal with colours the list shows each theme's, and the chosen
#    theme is shown in a sample to use or go back from before anything is
#    written; without them (NO_COLOR, a plain terminal, a download without
#    the colours) no escape sequence is printed and the prompts are as before
#  - karchy-themes.ps1 does the same in Windows' folders, in PowerShell: pwsh,
#    or the command in $PWSH (GitHub's runners have pwsh)
# Usage: tests/share-themes.sh [repo root]
set -uo pipefail
root=$(realpath "${1:-.}")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
pass=0 failures=0
check() { if [[ $2 == "$3" ]]; then pass=$((pass + 1)); else failures=$((failures + 1)); echo "FAIL: $1: got [$2] want [$3]"; fi; }

# ------------------------------------------------------------------ the build

"$root/packaging/share-themes/build" --out "$tmp/out" >/dev/null || { echo "FAIL: the build"; exit 1; }
mkdir -p "$tmp/bundle"
tar -xzf "$tmp/out/karchy-themes.tar.gz" -C "$tmp/bundle"
B=$tmp/bundle/karchy-themes

themes=$(find "$root/themes" -mindepth 2 -maxdepth 2 -name colors.toml | wc -l)
check "every theme is in the list" "$(wc -l <"$B/themes.tsv")" "$themes"
missing="" unfilled=""
apps=(alacritty.toml kitty.conf ghostty.conf foot.ini helix.toml neovim-colors.lua micro.micro btop.theme vesktop.css obsidian.css
  t3code.json claude.json codex.tmTheme opencode.json pi.json fcitx5-theme.conf)
while IFS=$'\t' read -r id _ _; do
  for file in "${apps[@]}"; do
    [[ -s $B/$id/$file ]] || missing+=" $id/$file"
    grep -q '{{' "$B/$id/$file" 2>/dev/null && unfilled+=" $id/$file"
  done
done <"$B/themes.tsv"
check "every theme has every app's file" "$missing" ""
check "no colour is left unfilled" "$unfilled" ""
check "the zip holds what the tarball does" \
  "$(bsdtar -tf "$tmp/out/karchy-themes.zip" | sed 's|/$||' | sort | md5sum)" \
  "$(tar -tzf "$tmp/out/karchy-themes.tar.gz" | sed 's|/$||' | sort | md5sum)"
bsdtar -xOf "$B/karchy-themes.vsix" extension/package.json >"$tmp/package.json"
check "the VS Code extension has every theme" "$(jq '.contributes.themes | length' "$tmp/package.json")" "$themes"
check "...each one's file in it" \
  "$(bsdtar -tf "$B/karchy-themes.vsix" | grep -c '^extension/themes/.*\.json$')" "$themes"
check "...named for VS Code's theme list" \
  "$(jq -r '.contributes.themes[] | select(.id == "karchy-nord") | .label' "$tmp/package.json")" "Karchy Nord"
check "...light themes as light" \
  "$(jq -r '.contributes.themes[] | select(.id == "karchy-catppuccin-latte") | .uiTheme' "$tmp/package.json")" "vs"
check "the installers are published with the themes" \
  "$(find "$tmp/out" -mindepth 1 -printf "%f\n" | sort | tr "\n" " ")" "karchy-themes.ps1 karchy-themes.sh karchy-themes.tar.gz karchy-themes.zip "
check "...fetching stable's themes by default" "$(grep -c '^released=stable$' "$tmp/out/karchy-themes.sh") $(grep -c "^  \$Released = 'stable'$" "$tmp/out/karchy-themes.ps1")" "1 1"
"$root/packaging/share-themes/build" --out "$tmp/out-nightly" --channel nightly >/dev/null || check "the nightly build" failed ok
check "...and nightly's from nightly's release" "$(grep -c '^released=nightly$' "$tmp/out-nightly/karchy-themes.sh") $(grep -c "^  \$Released = 'nightly'$" "$tmp/out-nightly/karchy-themes.ps1")" "1 1"
check "...the Linux one runnable" "$(stat -c %a "$tmp/out-nightly/karchy-themes.sh")" 755
# Which release each copy downloads from, seen by a curl that only says so.
mkdir -p "$tmp/asks/bin" "$tmp/asks/home"
printf '#!/bin/bash\necho "$2" >>%q\nexit 22\n' "$tmp/asks/urls" >"$tmp/asks/bin/curl"
chmod +x "$tmp/asks/bin/curl"
for copy in "$tmp/out/karchy-themes.sh" "$tmp/out-nightly/karchy-themes.sh"; do
  env -i HOME="$tmp/asks/home" PATH="$tmp/asks/bin:/usr/bin:/bin" KARCHY_THEMES_ANYWHERE=1 bash "$copy" list >/dev/null 2>&1
done
check "...each downloading its own channel's themes" "$(sed 's|.*/download/||' "$tmp/asks/urls" | tr '\n' ' ')" \
  "repo-stable/karchy-themes.tar.gz repo-nightly/karchy-themes.tar.gz "

# Each theme's colours, as the renderer resolves them, for the installers to
# draw the theme with.
nocolours="" badcolours=""
while IFS=$'\t' read -r id _ _; do
  for key in background foreground accent lighter_background muted dark_foreground color{0..15} \
    code_keyword code_function code_string code_operator code_value; do
    grep -q "^$key"$'\t' "$B/$id/colors.tsv" 2>/dev/null || nocolours+=" $id/$key"
  done
  grep -qvP '^[a-z0-9_]+\t#[0-9a-fA-F]{6}$' "$B/$id/colors.tsv" 2>/dev/null && badcolours+=" $id"
done <"$B/themes.tsv"
check "every theme has the colours it is drawn with" "$nocolours" ""
check "...each one a name and #rrggbb" "$badcolours" ""
check "...the ones its apps get" "$(sed -n $'s/^background\t//p' "$B/nord/colors.tsv")" \
  "$(sed -n 's/^background = "\(.*\)"$/\1/p' "$root/themes/nord/colors.toml")"

# ---------------------------------------------------- karchy-themes.sh at work

# A home with configs of its own, and stand-ins for VS Code's command and
# for signalling running apps.
H=$tmp/home
mkdir -p "$tmp/bin" "$H/.config/helix" "$H/.config/alacritty" "$H/.config/kitty" "$H/.config/micro" \
  "$H/.config/Code/User" "$H/.config/vesktop/settings" "$H/.config/obsidian" "$H/.config/nvim" \
  "$H/.config/btop" "$H/Notes/.obsidian"
# VS Code's command writes Node's warnings to its error output.
printf '#!/bin/bash\necho "$*" >>%q\necho "(node) DeprecationWarning" >&2\n' "$tmp/code.log" >"$tmp/bin/code"
printf '#!/bin/bash\nexit 1\n' >"$tmp/bin/pgrep"
printf '#!/bin/bash\nexit 0\n' >"$tmp/bin/pkill"
chmod +x "$tmp/bin"/*
printf 'theme = "onedark"\n\n[editor]\nline-number = "relative"\n' >"$H/.config/helix/config.toml"
printf '[general]\nimport = ["~/extra.toml"]\n\n[font]\nsize = 11\n' >"$H/.config/alacritty/alacritty.toml"
printf 'font_size 12' >"$H/.config/kitty/kitty.conf"
printf '{\n  "tabsize": 4,\n  "colorscheme": "monokai"\n}\n' >"$H/.config/micro/settings.json"
printf '{\n  "editor.fontSize": 14,\n  "workbench.colorTheme": "Default Dark+"\n}\n' >"$H/.config/Code/User/settings.json"
printf '{\n  "enabledThemes": [\n    "other.css"\n  ]\n}\n' >"$H/.config/vesktop/settings/settings.json"
printf '{"vaults":{"a1":{"path":"%s","ts":1}}}\n' "$H/Notes" >"$H/.config/obsidian/obsidian.json"
printf '{\n  "cssTheme": "Minimal"\n}\n' >"$H/Notes/.obsidian/appearance.json"
printf 'vim.o.number = true\n' >"$H/.config/nvim/init.lua"
printf 'color_theme = "Default"\nupdate_ms = 2000\n' >"$H/.config/btop/btop.conf"
# The coding agents: Claude Code and OpenCode with themes of their own, Codex
# with one in its [tui] table, Pi with no settings yet, T3 Code with an
# environment theme, and Fcitx 5's classic UI with its default.
mkdir -p "$H/.claude" "$H/.codex" "$H/.config/opencode" "$H/.pi/agent" "$H/.t3/userdata" "$H/.config/fcitx5/conf"
printf '{\n  "model": "opus",\n  "theme": "dark"\n}\n' >"$H/.claude/settings.json"
printf 'model = "gpt-6"\n\n[tui]\ntheme = "dracula"\nanimations = false\n\n[projects."/src"]\ntrust_level = "trusted"\n' >"$H/.codex/config.toml"
printf '{\n  "theme": {\n    "name": "tokyonight",\n    "mode": "dark"\n  }\n}\n' >"$H/.config/opencode/cli.json"
printf '{\n  "favorites": ["a"],\n  "defaultTheme": "ember"\n}\n' >"$H/.t3/userdata/settings.json"
printf 'Vertical Candidate List=False\nTheme=default\nFont="Sans 10"\n' >"$H/.config/fcitx5/conf/classicui.conf"
cp -a "$H" "$tmp/original"

# The agents' own commands, as far as the script uses them: `t3 theme` on T3
# Code's settings, OpenCode's version, and no session bus to reach Fcitx on.
mkdir -p "$tmp/agents"
cat >"$tmp/agents/t3" <<'EOF'
#!/bin/bash
settings=${T3CODE_HOME:-$HOME/.t3}/userdata/settings.json
[[ -s $settings ]] || echo '{}' >"$settings"
case "$1 $2" in
  "theme show")
    theme=$(jq -r '.defaultTheme // empty' "$settings")
    if [[ -n $theme ]]; then echo "Environment theme: \"$theme\"."; else echo "Environment theme: not set."; fi
    ;;
  "theme set") jq --indent 2 --arg t "$3" '.defaultTheme = $t' "$settings" >"$settings.new" && mv "$settings.new" "$settings" ;;
  "theme clear") jq --indent 2 'del(.defaultTheme)' "$settings" >"$settings.new" && mv "$settings.new" "$settings" ;;
esac
EOF
printf '#!/bin/bash\necho "%s"\n' "${OPENCODE_VERSION:-2.5.0}" >"$tmp/agents/opencode"
printf '#!/bin/bash\nexit 1\n' >"$tmp/agents/busctl"
chmod +x "$tmp/agents"/*

run() {
  env -i HOME="$H" PATH="$tmp/bin:$tmp/agents:/usr/bin:/bin" KARCHY_THEMES_ANYWHERE=1 \
    KARCHY_THEMES_URL="file://$tmp/out" bash "$root/packaging/share-themes/karchy-themes.sh" "$@"
}
# A TOML file's data as Python reads it, for Codex's config.
toml() { python3 -c 'import json, sys, tomllib; print(json.dumps(tomllib.load(open(sys.argv[1], "rb")), sort_keys=True))' "$1" 2>&1; }
# Two folders hold the same files with the same text: a JSON file the same
# data, as an app reads it (writing one again may space it differently).
# Empty folders, which a removed app leaves and nothing reads, don't count.
same_tree() {
  local a=$1 b=$2 file
  find "$a" "$b" -depth -type d -empty -delete 2>/dev/null
  if ! diff <(cd "$a" && find . -type f | sort) <(cd "$b" && find . -type f | sort); then
    echo different
    return
  fi
  while IFS= read -r file; do
    if [[ $file == *.json ]]; then
      [[ $(jq -S . "$a/$file" 2>&1) == "$(jq -S . "$b/$file" 2>&1)" ]] ||
        { diff <(jq -S . "$a/$file" 2>&1) <(jq -S . "$b/$file" 2>&1); echo different; return; }
    else
      cmp -s "$a/$file" "$b/$file" || { diff "$a/$file" "$b/$file"; echo different; return; }
    fi
  done < <(cd "$a" && find . -type f)
  echo same
}
same_home() { same_tree "$1" "$H"; }

all=alacritty,kitty,ghostty,foot,helix,neovim,micro,btop,vscode,discord,obsidian,t3code,claude,codex,opencode,pi,fcitx5
run --theme nord --apps "$all" >"$tmp/out.txt" 2>&1
check "it themes every app" "$?" "0"
C=$H/.config
check "Alacritty's theme" "$(cmp -s "$B/nord/alacritty.toml" "$C/alacritty/karchy-theme.toml" && echo same)" same
check "...loaded first, its other imports kept" "$(sed -n 2p "$C/alacritty/alacritty.toml")" \
  "import = ['$C/alacritty/karchy-theme.toml', \"~/extra.toml\"]"
check "kitty's theme" "$(cmp -s "$B/nord/kitty.conf" "$C/kitty/karchy-theme.conf" && echo same)" same
check "...included last, after its own settings" "$(cat "$C/kitty/kitty.conf")" \
  $'font_size 12\n# karchy-themes begin\ninclude karchy-theme.conf\n# karchy-themes end'
check "Ghostty's theme by name" "$(sed -n 2p "$C/ghostty/config")" "theme = karchy"
check "foot's theme, included first" "$(sed -n 2p "$C/foot/foot.ini")" "include=$C/foot/karchy-theme.ini"
check "Helix's theme, and its own turned off" "$(head -n 2 "$C/helix/config.toml")" \
  $'theme = "karchy" # karchy-themes\n# karchy-themes: theme = "onedark"'
check "Neovim's colour scheme" "$(cmp -s "$B/nord/neovim-colors.lua" "$H/.local/share/nvim/site/colors/karchy.lua" && echo same)" same
check "...chosen after its config's own" "$(tail -n 2 "$C/nvim/init.lua" | head -n 1)" 'pcall(vim.cmd.colorscheme, "karchy")'
check "micro's colour scheme, its other settings kept" "$(jq -c . "$C/micro/settings.json")" '{"tabsize":4,"colorscheme":"karchy"}'
check "btop's theme" "$(cat "$C/btop/btop.conf")" $'color_theme = "karchy"\nupdate_ms = 2000'
check "VS Code installs the extension" "$(sed 's|/tmp/[^ ]*/karchy-themes/|…/|' "$tmp/code.log")" "--install-extension …/karchy-themes.vsix --force"
check "...and chooses the theme" "$(jq -r '."workbench.colorTheme"' "$C/Code/User/settings.json")" "Karchy Nord"
check "Vesktop's theme, alone" "$(jq -c .enabledThemes "$C/vesktop/settings/settings.json")" '["karchy.theme.css"]'
check "...its file" "$(cmp -s "$B/nord/vesktop.css" "$C/vesktop/themes/karchy.theme.css" && echo same)" same
check "Obsidian's theme in each vault" "$(jq -r .cssTheme "$H/Notes/.obsidian/appearance.json")" "Karchy"
check "...with its manifest" "$(jq -r .name "$H/Notes/.obsidian/themes/Karchy/manifest.json")" "Karchy"
check "it says what it did" "$(sed -n 3p "$tmp/out.txt")" "Karchy's Nord theme in:"
check "T3 Code's theme" "$(cmp -s "$B/nord/t3code.json" "$H/.t3/userdata/themes/karchy.json" && echo same)" same
check "...chosen with t3 theme set, its other settings kept" "$(jq -c . "$H/.t3/userdata/settings.json")" '{"favorites":["a"],"defaultTheme":"karchy"}'
check "Claude Code's theme" "$(cmp -s "$B/nord/claude.json" "$H/.claude/themes/karchy.json" && echo same)" same
check "...chosen, its other settings kept" "$(jq -c . "$H/.claude/settings.json")" '{"model":"opus","theme":"custom:karchy"}'
check "Codex's theme" "$(cmp -s "$B/nord/codex.tmTheme" "$H/.codex/themes/karchy.tmTheme" && echo same)" same
check "...chosen in its [tui] table, its own turned off" "$(sed -n 3,6p "$H/.codex/config.toml")" \
  $'[tui]\ntheme = "karchy" # karchy-themes\n# karchy-themes: theme = "dracula"\nanimations = false'
check "...as TOML Codex reads" "$(toml "$H/.codex/config.toml")" \
  '{"model": "gpt-6", "projects": {"/src": {"trust_level": "trusted"}}, "tui": {"animations": false, "theme": "karchy"}}'
check "OpenCode's theme" "$(cmp -s "$B/nord/opencode.json" "$C/opencode/themes/karchy.json" && echo same)" same
check "...with the theme's background" "$(jq -r '.defs[.theme.background]' "$C/opencode/themes/karchy.json")" "$(sed -n $'s/^background\t//p' "$B/nord/colors.tsv")"
check "...chosen in OpenCode 2's cli.json" "$(jq -c .theme "$C/opencode/cli.json")" '{"name":"karchy","mode":"dark"}'
check "Pi's theme" "$(cmp -s "$B/nord/pi.json" "$H/.pi/agent/themes/karchy-system.json" && echo same)" same
check "...chosen in a new settings.json" "$(jq -c . "$H/.pi/agent/settings.json")" '{"theme":"karchy-system"}'
check "Fcitx 5's theme" "$(cmp -s "$B/nord/fcitx5-theme.conf" "$H/.local/share/fcitx5/themes/karchy/theme.conf" && echo same)" same
check "...chosen, its other settings kept" "$(cat "$C/fcitx5/conf/classicui.conf")" $'Vertical Candidate List=False\nTheme=karchy\nFont="Sans 10"'

cp -a "$H" "$tmp/after-nord"
: >"$tmp/code.log"
run update >/dev/null 2>&1
check "an update with nothing new changes nothing" "$(same_home "$tmp/after-nord")" same

run --theme lumon --apps "$all" >/dev/null 2>&1
check "another theme replaces the theme file" "$(cmp -s "$B/lumon/kitty.conf" "$C/kitty/karchy-theme.conf" && echo same)" same
for file in .config/{alacritty/alacritty.toml,kitty/kitty.conf,helix/config.toml,nvim/init.lua,foot/foot.ini,ghostty/config,btop/btop.conf,micro/settings.json,fcitx5/conf/classicui.conf} \
  .claude/settings.json .codex/config.toml .pi/agent/settings.json .t3/userdata/settings.json; do
  check "...and leaves $file as it was" "$(cmp -s "$tmp/after-nord/$file" "$H/$file" && echo same)" same
done
check "...OpenCode's light theme as light" "$(run --theme catppuccin-latte --apps opencode >/dev/null 2>&1; jq -r .theme.mode "$C/opencode/cli.json")" "light"
run --theme lumon --apps "$all" >/dev/null 2>&1
check "...VS Code's theme follows" "$(jq -r '."workbench.colorTheme"' "$C/Code/User/settings.json")" "Karchy Lumon"

run --theme lumon --apps helix,kitty >/dev/null 2>&1
check "fewer apps: the others lose the theme" "$(jq -r .colorscheme "$C/micro/settings.json")" "monokai"
check "...and their theme files" "$(ls "$C/alacritty")" "alacritty.toml"
check "...and the apps it keeps keep it" "$(head -n 1 "$C/helix/config.toml")" 'theme = "karchy" # karchy-themes'

run remove >"$tmp/out.txt" 2>&1
check "remove says where from" "$(cat "$tmp/out.txt")" "Karchy's theme is out of: Helix, kitty."
run --theme nord --apps "$all" >/dev/null 2>&1
run remove >/dev/null 2>&1
check "remove gives the home back as it was" "$(same_home "$tmp/original")" same
check "...VS Code's extension uninstalled" "$(tail -n 1 "$tmp/code.log")" "--uninstall-extension nulifyer.karchy-themes"

# Chosen at the prompts: Enter alone asks again, then Nord by its number,
# kitty and Helix by theirs (2 and 5), the script itself read from a pipe as
# `curl | bash` gives it.
nord=$(grep -n $'^nord\t' "$B/themes.tsv" | cut -d: -f1)
rm -rf "$H" && cp -a "$tmp/original" "$H"
printf '\n%s\n2 5\n' "$nord" | timeout 20 script -qec "env -i HOME='$H' PATH='$tmp/bin:/usr/bin:/bin' KARCHY_THEMES_ANYWHERE=1 KARCHY_THEMES_URL='file://$tmp/out' bash < '$root/packaging/share-themes/karchy-themes.sh'" /dev/null >"$tmp/terminal" 2>&1
check "the prompts take a theme and apps by number" "$(sed -n 's/^apps=//p; s/^theme=//p' "$C/karchy-themes/choices" | tr '\n' ' ')" "nord kitty helix "
printf '1\n' | timeout 20 script -qec "env -i HOME='$H' PATH='$tmp/bin:/usr/bin:/bin' KARCHY_THEMES_ANYWHERE=1 KARCHY_THEMES_URL='file://$tmp/out' bash '$root/packaging/share-themes/karchy-themes.sh'" /dev/null >"$tmp/terminal" 2>&1
check "run again, it offers to update" "$(grep -c "Karchy's Nord theme is in: kitty, Helix." "$tmp/terminal")" 1
check "...and does" "$(grep -c "Karchy's Nord theme in:" "$tmp/terminal")" 1
check "a theme that isn't there is refused" "$(run --theme nope --apps kitty 2>&1 | tail -n 1)" \
  'karchy-themes: there is no theme "nope"; karchy-themes.sh list shows them'

fresh() { rm -rf "$H" && cp -a "$tmp/original" "$H"; }

# The theme's colours in the terminal. terminal <settings> <answers> runs the
# script in a terminal with those settings and types the answers, leaving what
# the terminal showed in $tmp/terminal and that without its colours in
# $tmp/plain. The terminal is $wide characters wide. A colour as an escape
# sequence has it: "46;52;64" for #2e3440.
E=$'\033'
wide=80
terminal() {
  printf '%b' "$2" | timeout 20 script -qec "stty cols $wide; env -i HOME='$H' PATH='$tmp/bin:/usr/bin:/bin' $1 KARCHY_THEMES_ANYWHERE=1 KARCHY_THEMES_URL='file://${3:-$tmp/out}' bash < '$root/packaging/share-themes/karchy-themes.sh'; echo \"exit=\$?\"" /dev/null 2>&1 |
    tr -d '\r' >"$tmp/terminal"
  sed "s/$E\\[[0-9;]*m//g" "$tmp/terminal" >"$tmp/plain"
}
# The lines it coloured, without their colours.
coloured() { grep -F "${E}[" "$tmp/terminal" | sed "s/$E\\[[0-9;]*m//g"; }
# The name of the theme with a number in the list.
named() { sed -n "$1p" "$B/themes.tsv" | cut -f2; }
# The first number of the second of two columns, and the rows of three.
half=$(((themes + 1) / 2 + 1)) third=$(((themes + 2) / 3))
rgb() {
  local hex
  hex=$(sed -n "s/^$2"$'\t''#//p' "$B/$1/colors.tsv")
  printf '%d;%d;%d' "0x${hex:0:2}" "0x${hex:2:2}" "0x${hex:4:2}"
}
lumon=$(grep -n $'^lumon\t' "$B/themes.tsv" | cut -d: -f1)
swatch="${E}[48;2;$(rgb nord background)m${E}[38;2;$(rgb nord foreground)m Aa ${E}[48;2;$(rgb nord accent)m ${E}[48;2;$(rgb nord color1)m "

# Nord looked at and turned down, then Lumon taken with Enter.
fresh
terminal "COLORTERM=truecolor TERM=xterm" "$nord\nx\nn\n$lumon\n\n2 5\n"
check "colour: each theme has its colours before its name" "$(grep -cF "$swatch" "$tmp/terminal")" 2
check "...which say light without the word" "$(grep -c '(light)' "$tmp/plain")" 0
check "...two columns in 80 characters" "$(grep -c "^  1  Aa         $(named 1)  *$half  Aa         $(named "$half")\$" "$tmp/plain")" 2
check "...no line wider than that" "$(coloured | awk 'length($0) > 80' | wc -l)" 0
check "colour: the chosen theme is shown in a sample" \
  "$(grep -cF "${E}[48;2;$(rgb nord background)m${E}[38;2;$(rgb nord muted)m  2 ${E}[38;2;$(rgb nord code_keyword)mdef ${E}[38;2;$(rgb nord code_function)mgreet" "$tmp/terminal")" 1
check "...its lines all one width" "$(coloured | grep -E '^  ( +[1-4] | NORMAL  hello.py)' | awk '{ print length($0) }' | sort -u)" 42
check "...with its terminal colours" "$(grep -cF "${E}[48;2;$(rgb nord color1)m  ${E}[48;2;$(rgb nord color2)m  ${E}[48;2;$(rgb nord color3)m  " "$tmp/terminal")" 1
check "...every line ending the colours" "$(grep -F "${E}[" "$tmp/terminal" | grep -vc "$E\\[0m\( [A-Z][A-Za-z0-9 ]*\)\?$")" 0
check "colour: it asks before using the theme, again on a wrong answer" "$(grep -c '^Use Nord? \[Y/n\]: ' "$tmp/plain")" 2
check "...which is told what to type" "$(grep -c 'Type y or n\.$' "$tmp/plain")" 1
check "...n shows the themes again" "$(grep -c '^Themes (pictures' "$tmp/plain")" 2
check "...and Enter uses the theme shown" "$(sed -n 's/^apps=//p; s/^theme=//p' "$C/karchy-themes/choices" | tr '\n' ' ')" "lumon kitty helix "

wide=120
fresh
terminal "COLORTERM=truecolor TERM=xterm" "$nord\n\n2\n"
check "...three columns in 120" "$(grep -c "^  1  Aa         $(named 1)  *$((third + 1))  Aa         $(named $((third + 1)))  *$((2 * third + 1))  Aa         $(named $((2 * third + 1)))\$" "$tmp/plain")" 1
wide=40
fresh
terminal "COLORTERM=truecolor TERM=xterm" "$nord\n\n2\n"
check "...one in 40" "$(grep -c "^ $themes  Aa         $(named "$themes")\$" "$tmp/plain")" 1
wide=80

# Ctrl+D at the sample: nothing was written.
fresh
terminal "COLORTERM=truecolor TERM=xterm" "nord\n\004"
check "colour: Ctrl+D at the sample ends it" "$(tail -n 1 "$tmp/plain")" "exit=130"
check "...with nothing written" "$(same_home "$tmp/original")" same

# 256 colours where the terminal has those, none where it has none.
fresh
terminal "TERM=xterm-256color" "nord\ny\n2\n"
check "256 colours: the nearest of them" "$(grep -c "^  1 $E\\[48;5;[0-9]*m$E\\[38;5;[0-9]*m Aa " "$tmp/terminal")" 1
check "...a dark blue-grey as a grey, not the cube's teal" "$(grep -c "^  $E\\[48;5;23[2-9]m$E\\[38;5;[0-9]*m  1 " "$tmp/terminal")" 1
check "...and no 24-bit ones" "$(grep -c ';2;' "$tmp/terminal")" 0
check "...the sample asked about" "$(sed -n 's/^theme=//p' "$C/karchy-themes/choices")" "nord"
plain_run() {
  fresh
  terminal "$1" "$nord\n2\n" "${2:-}"
  check "$3: no escape sequence is printed" "$(grep -c "$E" "$tmp/terminal")" 0
  check "...light themes are named so" "$(grep -c 'Catppuccin Latte (light)' "$tmp/plain")" 1
  check "...and the theme is used as typed" "$(sed -n 's/^apps=//p; s/^theme=//p' "$C/karchy-themes/choices" | tr '\n' ' ')" "nord kitty "
}
plain_run "COLORTERM=truecolor TERM=xterm-256color NO_COLOR=1" "" "NO_COLOR"
plain_run "COLORTERM=truecolor TERM=xterm KARCHY_THEMES_COLOR=truecolor NO_COLOR=1" "" "NO_COLOR over KARCHY_THEMES_COLOR"
plain_run "TERM=xterm" "" "a terminal without the colours"
plain_run "TERM=dumb" "" "a plain terminal"
plain_run "COLORTERM=truecolor TERM=xterm KARCHY_THEMES_COLOR=none" "" "KARCHY_THEMES_COLOR=none"
mkdir -p "$tmp/bare/karchy-themes" "$tmp/bare-out"
cp -a "$B/." "$tmp/bare/karchy-themes/"
rm -f "$tmp/bare/karchy-themes"/*/colors.tsv
tar -czf "$tmp/bare-out/karchy-themes.tar.gz" -C "$tmp/bare" karchy-themes
plain_run "COLORTERM=truecolor TERM=xterm" "$tmp/bare-out" "a download without the colours"
fresh

# A block whose end line was deleted by hand: the lines after it stay.
fresh
run --theme nord --apps kitty >/dev/null 2>&1
sed -i '/^# karchy-themes end$/d' "$C/kitty/kitty.conf"
printf 'map x y\n' >>"$C/kitty/kitty.conf"
run update >/dev/null 2>&1
check "a block missing its end keeps the person's lines after it" "$(grep -cx 'map x y' "$C/kitty/kitty.conf")" 1

# A setting the person changed after the theme went in stays on remove.
fresh
run --theme nord --apps micro,btop >/dev/null 2>&1
jq '.colorscheme = "gruvbox"' "$C/micro/settings.json" >"$tmp/s" && cat "$tmp/s" >"$C/micro/settings.json"
sed -i 's/^color_theme = .*/color_theme = "TTY"/' "$C/btop/btop.conf"
run remove >/dev/null 2>&1
check "remove keeps a colour scheme chosen since" "$(jq -r .colorscheme "$C/micro/settings.json")" "gruvbox"
check "...and a btop theme chosen since" "$(grep color_theme "$C/btop/btop.conf")" 'color_theme = "TTY"'

# Discord: each client's own setting goes back to it, though another one
# appeared in between.
fresh
mv "$C/vesktop" "$C/Vencord"
run --theme nord --apps discord >/dev/null 2>&1
mkdir -p "$C/vesktop/settings"
printf '{"enabledThemes":["mine.css"]}\n' >"$C/vesktop/settings/settings.json"
run remove >/dev/null 2>&1
check "Vencord gets its own theme back" "$(jq -c .enabledThemes "$C/Vencord/settings/settings.json")" '["other.css"]'
check "...and Vesktop, new since, keeps its own" "$(jq -c .enabledThemes "$C/vesktop/settings/settings.json")" '["mine.css"]'

# Alacritty: a config with general's keys dotted and no [general] table stays
# valid TOML, and 0.13 gets the import at the top level.
fresh
printf 'general.live_config_reload = true\n\n[font]\nsize = 11\n' >"$C/alacritty/alacritty.toml"
cp "$C/alacritty/alacritty.toml" "$tmp/alacritty.toml"
run --theme nord --apps alacritty >/dev/null 2>&1
check "Alacritty: dotted general keys stay valid TOML with the import" \
  "$(python3 -c 'import sys, tomllib; d = tomllib.load(open(sys.argv[1], "rb")); print(d["general"]["live_config_reload"], d["general"]["import"] == [sys.argv[2]])' \
    "$C/alacritty/alacritty.toml" "$C/alacritty/karchy-theme.toml" 2>&1)" "True True"
run remove >/dev/null 2>&1
check "...and remove gives it back" "$(cmp -s "$tmp/alacritty.toml" "$C/alacritty/alacritty.toml" && echo same)" same
mkdir -p "$tmp/bin-0.13"
printf '#!/bin/bash\necho "alacritty 0.13.2"\n' >"$tmp/bin-0.13/alacritty"
chmod +x "$tmp/bin-0.13/alacritty"
printf '[font]\nsize = 11\n' >"$C/alacritty/alacritty.toml"
env -i HOME="$H" PATH="$tmp/bin-0.13:$tmp/bin:/usr/bin:/bin" KARCHY_THEMES_ANYWHERE=1 KARCHY_THEMES_URL="file://$tmp/out" \
  bash "$root/packaging/share-themes/karchy-themes.sh" --theme nord --apps alacritty >/dev/null 2>&1
check "Alacritty 0.13: the import at the top level" "$(head -n 1 "$C/alacritty/alacritty.toml")" \
  "import = ['$C/alacritty/karchy-theme.toml'] # karchy-themes"
run remove >/dev/null 2>&1

# foot before 1.22 reads [colors], not [colors-dark]: the theme follows the
# foot there is (this one refuses [colors-dark], as an old one does).
fresh
mkdir -p "$tmp/bin-foot"
# shellcheck disable=SC2016  # $HOME is for the stand-in to expand
printf '#!/bin/bash\n! grep -q "^\\[colors-dark\\]" "$HOME/.config/foot/karchy-theme.ini"\n' >"$tmp/bin-foot/foot"
chmod +x "$tmp/bin-foot/foot"
env -i HOME="$H" PATH="$tmp/bin-foot:$tmp/bin:/usr/bin:/bin" KARCHY_THEMES_ANYWHERE=1 KARCHY_THEMES_URL="file://$tmp/out" \
  bash "$root/packaging/share-themes/karchy-themes.sh" --theme nord --apps foot >/dev/null 2>&1
check "an older foot gets [colors]" "$(head -n 1 "$C/foot/karchy-theme.ini")" "[colors]"
check "the shared themes leave out karchy's glass" "$(grep -c -e '^blur=' -e '^dynamic_background_opacity' "$B/nord/foot.ini" "$B/nord/kitty.conf" | cut -d: -f2 | tr '\n' ' ')" "0 0 "
run remove >/dev/null 2>&1

# An empty settings file, and Arch's own VS Code build (Code - OSS).
fresh
: >"$C/micro/settings.json"
mv "$C/Code" "$C/Code - OSS"
run --theme nord --apps micro,vscode >/dev/null 2>&1
check "an empty settings file gets the setting" "$(jq -r .colorscheme "$C/micro/settings.json")" "karchy"
check "Code - OSS's settings choose the theme" "$(jq -r '."workbench.colorTheme"' "$C/Code - OSS/User/settings.json")" "Karchy Nord"
check "...and no settings for Microsoft's build appear" "$(ls -d "$C/Code" 2>/dev/null)" ""

# An app that can't be themed stops the run; remove still finds the apps
# themed before it.
fresh
chmod 444 "$C/helix/config.toml"
run --theme nord --apps kitty,helix >/dev/null 2>&1
check "a config it can't write stops the run" "$?" "1"
chmod 644 "$C/helix/config.toml"
run remove >/dev/null 2>&1
check "...and remove takes the theme out of the apps done before it" \
  "$(cmp -s "$tmp/original/.config/kitty/kitty.conf" "$C/kitty/kitty.conf" && echo same)" same

# Codex: a config without a [tui] table gets one of its own at the end, and
# remove gives the file back.
fresh
printf 'model = "gpt-6"\n\n[projects."/src"]\ntrust_level = "trusted"\n' >"$H/.codex/config.toml"
cp "$H/.codex/config.toml" "$tmp/codex.toml"
run --theme nord --apps codex >/dev/null 2>&1
check "Codex without a [tui] table: one of its own" "$(toml "$H/.codex/config.toml")" \
  '{"model": "gpt-6", "projects": {"/src": {"trust_level": "trusted"}}, "tui": {"theme": "karchy"}}'
run remove >/dev/null 2>&1
check "...and remove gives the file back" "$(cmp -s "$tmp/codex.toml" "$H/.codex/config.toml" && echo same)" same
# Another theme picked in Codex's /theme since, which rewrites the line: it
# stays, and the theme karchy's turned off doesn't come back beside it.
fresh
run --theme nord --apps codex >/dev/null 2>&1
sed -i 's/^theme = "karchy" # karchy-themes$/theme = "ansi"/' "$H/.codex/config.toml"
run remove >/dev/null 2>&1
check "Codex: a theme picked since stays, alone" "$(toml "$H/.codex/config.toml" | jq -c .tui)" '{"animations":false,"theme":"ansi"}'
check "...with none of karchy-themes' lines" "$(grep -c karchy "$H/.codex/config.toml")" 0
# tui as dotted keys: no [tui] table can join them, so it says how instead.
fresh
printf 'tui.animations = false\n' >"$H/.codex/config.toml"
run --theme nord --apps codex >"$tmp/out.txt" 2>&1
check "Codex with dotted tui keys: the config is left alone" "$(cat "$H/.codex/config.toml")" 'tui.animations = false'
check "...and it says how to choose the theme" "$(grep -c '^Codex: choose karchy in /theme\.$' "$tmp/out.txt")" 1
run remove >/dev/null 2>&1

# OpenCode 1 keeps its theme in tui.json, as a name.
fresh
mkdir -p "$tmp/opencode-1"
printf '#!/bin/bash\necho "1.4.3"\n' >"$tmp/opencode-1/opencode"
chmod +x "$tmp/opencode-1/opencode"
printf '{\n  "theme": "gruvbox"\n}\n' >"$C/opencode/tui.json"
env -i HOME="$H" PATH="$tmp/opencode-1:$tmp/bin:$tmp/agents:/usr/bin:/bin" KARCHY_THEMES_ANYWHERE=1 KARCHY_THEMES_URL="file://$tmp/out" \
  bash "$root/packaging/share-themes/karchy-themes.sh" --theme nord --apps opencode >/dev/null 2>&1
check "OpenCode 1: the theme in tui.json" "$(jq -r .theme "$C/opencode/tui.json")" "karchy"
check "...and cli.json left alone" "$(jq -c .theme "$C/opencode/cli.json")" '{"name":"tokyonight","mode":"dark"}'
run remove >/dev/null 2>&1
check "...and remove puts its own back" "$(jq -r .theme "$C/opencode/tui.json")" "gruvbox"

# T3 Code: a theme set since stays.
fresh
run --theme nord --apps t3code >/dev/null 2>&1
PATH=$tmp/agents:$PATH HOME=$H "$tmp/agents/t3" theme set nightfall
run remove >/dev/null 2>&1
check "T3 Code: a theme set since stays" "$(jq -r .defaultTheme "$H/.t3/userdata/settings.json")" "nightfall"

# --------------------------------------------------- karchy-themes.ps1 at work

PWSH=${PWSH:-pwsh}
if ! command -v "$PWSH" >/dev/null 2>&1; then
  echo "skipped karchy-themes.ps1, as PowerShell (pwsh) isn't installed"
  echo "passed: $pass, failed: $failures"
  ((failures == 0))
  exit
fi

W=$tmp/windows
A=$W/AppData/Roaming L=$W/AppData/Local
mkdir -p "$A/helix" "$A/alacritty" "$A/Code/User" "$A/vesktop/settings" "$A/obsidian" "$L/nvim" "$W/.config/micro" "$W/Notes/.obsidian"
printf 'theme = "onedark"\r\n\r\n[editor]\r\nline-number = "relative"\r\n' >"$A/helix/config.toml"
printf '[font]\r\nsize = 11\r\n' >"$A/alacritty/alacritty.toml"
printf '{\n  "tabsize": 4\n}\n' >"$W/.config/micro/settings.json"
printf '{\n  // my settings\n  "editor.fontSize": 14\n}\n' >"$A/Code/User/settings.json"
printf '{"enabledThemes":["other.css"]}\n' >"$A/vesktop/settings/settings.json"
printf '{"vaults":{"a1":{"path":"%s","ts":1}}}\n' "$W/Notes" >"$A/obsidian/obsidian.json"
printf '{"cssTheme":"Minimal"}\n' >"$W/Notes/.obsidian/appearance.json"
# The agents keep their folders in the home folder there too. No t3 command:
# T3 Code gets the theme to choose.
mkdir -p "$W/.claude" "$W/.codex" "$W/.config/opencode" "$W/.pi/agent" "$W/.t3/userdata"
printf '{"model":"opus","theme":"dark"}\n' >"$W/.claude/settings.json"
printf 'model = "gpt-6"\r\n\r\n[tui]\r\ntheme = "dracula"\r\nanimations = false\r\n' >"$W/.codex/config.toml"
printf '{"theme":{"name":"tokyonight","mode":"dark"}}\n' >"$W/.config/opencode/cli.json"
cp -a "$W" "$tmp/windows-original"
: >"$tmp/code.log"

# Nothing of this computer's environment reaches the script, as with run: a
# variable such as XDG_CONFIG_HOME (GitHub's runners set it) would move an
# app's folder out of the test's Windows home. PowerShell keeps its own
# caches in HOME, outside it.
pwsh_bin=$(command -v "$PWSH")
mkdir -p "$tmp/pwsh-home"
ps() {
  env -i HOME="$tmp/pwsh-home" APPDATA="$A" LOCALAPPDATA="$L" USERPROFILE="$W" KARCHY_THEMES_URL="$tmp/out" \
    PATH="$tmp/bin:/usr/bin:/bin" "$pwsh_bin" -NoProfile -NonInteractive -File "$root/packaging/share-themes/karchy-themes.ps1" "$@"
}
same_windows() { same_tree "$1" "$W"; }

ps -Theme nord -Apps alacritty,helix,neovim,micro,vscode,discord,obsidian,t3code,claude,codex,opencode,pi >"$tmp/out.txt" 2>&1
check "PowerShell: it says what it did" "$(grep -c "Karchy's Nord theme in:" "$tmp/out.txt")" 1 || cat "$tmp/out.txt"
check "PowerShell: Alacritty's theme, loaded first" "$(head -n 1 "$A/alacritty/alacritty.toml" | tr -d '\r')" \
  "general.import = ['$A/alacritty/karchy-theme.toml'] # karchy-themes"
check "PowerShell: Helix's theme, its own turned off, Windows line ends kept" "$(head -n 2 "$A/helix/config.toml")" \
  $'theme = "karchy" # karchy-themes\r\n# karchy-themes: theme = "onedark"\r'
check "PowerShell: Helix's theme file" "$(cmp -s "$B/nord/helix.toml" "$A/helix/themes/karchy.toml" && echo same)" same
check "PowerShell: Neovim's colour scheme" "$(cmp -s "$B/nord/neovim-colors.lua" "$L/nvim-data/site/colors/karchy.lua" && echo same)" same
check "PowerShell: ...chosen in a new init.lua" "$(sed -n 2p "$L/nvim/init.lua")" 'pcall(vim.cmd.colorscheme, "karchy")'
check "PowerShell: micro's colour scheme" "$(jq -c . "$W/.config/micro/settings.json")" '{"tabsize":4,"colorscheme":"karchy"}'
check "PowerShell: VS Code installs the extension" "$(grep -c -- '--install-extension' "$tmp/code.log")" 1
check "PowerShell: ...and leaves settings with comments alone" "$(cmp -s "$tmp/windows-original/AppData/Roaming/Code/User/settings.json" "$A/Code/User/settings.json" && echo same)" same
check "PowerShell: ...saying how to choose the theme" "$(grep -c 'choose "Karchy Nord" in Preferences: Color Theme' "$tmp/out.txt")" 1
check "PowerShell: Vesktop's theme, alone" "$(jq -c .enabledThemes "$A/vesktop/settings/settings.json")" '["karchy.theme.css"]'
check "PowerShell: Obsidian's theme" "$(jq -r .cssTheme "$W/Notes/.obsidian/appearance.json")" "Karchy"
check "PowerShell: the JSON it writes has no byte-order mark" "$(head -c 1 "$W/.config/micro/settings.json")" "{"
check "PowerShell: T3 Code's theme" "$(cmp -s "$B/nord/t3code.json" "$W/.t3/userdata/themes/karchy.json" && echo same)" same
check "PowerShell: ...to choose, without its t3 command" "$(grep -c '^T3 Code: choose Karchy in Settings > Appearance\.$' "$tmp/out.txt")" 1
check "PowerShell: Claude Code's theme, chosen" "$(cmp -s "$B/nord/claude.json" "$W/.claude/themes/karchy.json" && jq -c . "$W/.claude/settings.json")" '{"model":"opus","theme":"custom:karchy"}'
check "PowerShell: Codex's theme" "$(cmp -s "$B/nord/codex.tmTheme" "$W/.codex/themes/karchy.tmTheme" && echo same)" same
check "PowerShell: ...chosen in its [tui] table, Windows line ends kept" "$(sed -n 3,6p "$W/.codex/config.toml")" \
  $'[tui]\r\ntheme = "karchy" # karchy-themes\r\n# karchy-themes: theme = "dracula"\r\nanimations = false\r'
check "PowerShell: ...as TOML Codex reads" "$(toml "$W/.codex/config.toml")" '{"model": "gpt-6", "tui": {"animations": false, "theme": "karchy"}}'
check "PowerShell: OpenCode's theme, chosen in cli.json" "$(cmp -s "$B/nord/opencode.json" "$W/.config/opencode/themes/karchy.json" && jq -c .theme "$W/.config/opencode/cli.json")" '{"name":"karchy","mode":"dark"}'
check "PowerShell: Pi's theme, chosen" "$(cmp -s "$B/nord/pi.json" "$W/.pi/agent/themes/karchy-system.json" && jq -c . "$W/.pi/agent/settings.json")" '{"theme":"karchy-system"}'

cp -a "$W" "$tmp/windows-after"
ps update >/dev/null 2>&1
check "PowerShell: an update with nothing new changes nothing" "$(same_windows "$tmp/windows-after")" same
ps remove >"$tmp/out.txt" 2>&1
check "PowerShell: remove says where from" "$(grep -c "Karchy's theme is out of: Alacritty, Helix, Neovim, micro, VS Code, Discord (Vesktop, Vencord), Obsidian, T3 Code, Claude Code, Codex, OpenCode, Pi." "$tmp/out.txt")" 1
check "PowerShell: remove gives the folders back as they were" "$(same_windows "$tmp/windows-original")" same

printf '%s\n2\n' "$nord" | env -i HOME="$tmp/pwsh-home" APPDATA="$A" LOCALAPPDATA="$L" USERPROFILE="$W" KARCHY_THEMES_URL="$tmp/out" PATH="$tmp/bin:/usr/bin:/bin" \
  "$pwsh_bin" -NoProfile -File "$root/packaging/share-themes/karchy-themes.ps1" >"$tmp/out.txt" 2>&1
check "PowerShell: the prompts take a theme and apps by number" "$(sed -n 's/^apps=//p; s/^theme=//p' "$A/karchy-themes/choices" | tr '\n' ' ')" "nord helix "

# The theme's colours, as karchy-themes.sh draws them. Windows PowerShell
# reads a script file without a byte-order mark as the system's code page and
# has no `e, so the script is plain ASCII and builds its escape sequences.
check "PowerShell: the script is plain ASCII, with no \`e" \
  "$(grep -cP '[^\x00-\x7F]|`e' "$root/packaging/share-themes/karchy-themes.ps1")" 0
check "PowerShell: no colours where the output isn't a window" "$(grep -c "$E" "$tmp/out.txt")" 0
check "...light themes named so" "$(grep -c 'Catppuccin Latte (light)' "$tmp/out.txt")" 1
ps_answers() {
  ps remove >/dev/null 2>&1
  printf '%b' "$1" | env -i HOME="$tmp/pwsh-home" "${@:2}" APPDATA="$A" LOCALAPPDATA="$L" USERPROFILE="$W" KARCHY_THEMES_URL="$tmp/out" PATH="$tmp/bin:/usr/bin:/bin" \
    "$pwsh_bin" -NoProfile -File "$root/packaging/share-themes/karchy-themes.ps1" 2>&1 | tr -d '\r' >"$tmp/terminal"
  sed "s/$E\\[[0-9;]*m//g" "$tmp/terminal" >"$tmp/plain"
}
ps_answers "$nord\nx\nn\n$lumon\n\n2\n" KARCHY_THEMES_COLOR=truecolor
check "PowerShell colour: each theme has its colours before its name" "$(grep -cF "$swatch" "$tmp/terminal")" 2
check "...two columns in 80 characters" "$(grep -c "^  1  Aa         $(named 1)  *$half  Aa         $(named "$half")\$" "$tmp/plain")" 2
check "PowerShell colour: the chosen theme is shown in a sample" \
  "$(grep -cF "${E}[48;2;$(rgb nord background)m${E}[38;2;$(rgb nord muted)m  2 ${E}[38;2;$(rgb nord code_keyword)mdef ${E}[38;2;$(rgb nord code_function)mgreet" "$tmp/terminal")" 1
check "...its lines all one width" "$(coloured | grep -E '^  ( +[1-4] | NORMAL  hello.py)' | awk '{ print length($0) }' | sort -u)" 42
check "...with its terminal colours" "$(grep -cF "${E}[48;2;$(rgb nord color1)m  ${E}[48;2;$(rgb nord color2)m  ${E}[48;2;$(rgb nord color3)m  " "$tmp/terminal")" 1
check "...every line ending the colours" "$(grep -F "${E}[" "$tmp/terminal" | grep -vc "$E\\[0m\( [A-Z][A-Za-z0-9 ]*\)\?$")" 0
check "PowerShell colour: it asks before using the theme, again on a wrong answer" "$(grep -c '^Use Nord? \[Y/n\]: ' "$tmp/plain")" 2
check "...n shows the themes again" "$(grep -c '^Themes (pictures' "$tmp/plain")" 2
check "...and Enter uses the theme shown" "$(sed -n 's/^apps=//p; s/^theme=//p' "$A/karchy-themes/choices" | tr '\n' ' ')" "lumon helix "
ps_answers "$nord\n2\n" KARCHY_THEMES_COLOR=truecolor NO_COLOR=1
check "PowerShell NO_COLOR: no escape sequence is printed" "$(grep -c "$E" "$tmp/terminal")" 0
check "...and the theme is used as typed" "$(sed -n 's/^apps=//p; s/^theme=//p' "$A/karchy-themes/choices" | tr '\n' ' ')" "nord helix "
ps remove >/dev/null 2>&1

ps -Theme nope -Apps helix >"$tmp/out.txt" 2>&1
check "PowerShell: run as a file, a failure is its exit code" "$?" "1"
check "...saying why" "$(grep -c 'karchy-themes: there is no theme "nope"' "$tmp/out.txt")" 1
ps -Theme nord -Apps micro,discord >/dev/null 2>&1
jq '.colorscheme = "gruvbox"' "$W/.config/micro/settings.json" >"$tmp/s" && cat "$tmp/s" >"$W/.config/micro/settings.json"
ps remove >/dev/null 2>&1
check "PowerShell: remove keeps a colour scheme chosen since" "$(jq -r .colorscheme "$W/.config/micro/settings.json")" "gruvbox"
check "PowerShell: ...and gives Vesktop its own list back, as a list" "$(jq -c .enabledThemes "$A/vesktop/settings/settings.json")" '["other.css"]'

echo "passed: $pass, failed: $failures"
((failures == 0))
