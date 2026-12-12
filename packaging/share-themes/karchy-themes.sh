#!/bin/bash
# karchy's themes in the apps of any Linux computer. Run it with
#
#   bash <(curl -fsSL https://github.com/Nulifyer/karchy/releases/download/repo-stable/karchy-themes.sh)
#
# and choose a theme and the apps to give it. Running it again brings them up
# to date with karchy's newest release of the theme, or changes or removes it.
#
# Usage: karchy-themes.sh [--theme <theme>] [--apps <app,app,...>] [--nightly]
#        karchy-themes.sh update     the same theme and apps, as released now
#        karchy-themes.sh remove     karchy's theme out of every app
#        karchy-themes.sh list       the themes and apps
#
# Each app gets a theme file of its own and one line in its config that loads
# it, marked "karchy-themes", so changing the theme only replaces the file and
# removing it takes the line out again. A setting the theme replaces (Helix's
# theme, VS Code's colour theme) is kept and put back on remove.
#
# The list shows each theme's colours, and a sample of the chosen theme to
# confirm, in a terminal with 24-bit or 256 colours. NO_COLOR leaves them out;
# KARCHY_THEMES_COLOR=truecolor, 256 or none chooses for the terminal.
#
# KARCHY_THEMES_URL fetches the themes from another address (a folder with
# karchy-themes.tar.gz, as packaging/share-themes/build makes it).
set -euo pipefail

# The channel whose release this copy came from, whose themes it fetches;
# packaging/share-themes/build sets it. --nightly fetches nightly's.
released=stable

CONFIG=${XDG_CONFIG_HOME:-$HOME/.config}
DATA=${XDG_DATA_HOME:-$HOME/.local/share}
STATE=$CONFIG/karchy-themes
CHOICES=$STATE/choices
MARK=karchy-themes

APPS=(alacritty kitty ghostty foot helix neovim micro btop vscode discord obsidian t3code claude codex opencode pi fcitx5)
declare -A APP_NAME=(
  [alacritty]=Alacritty [kitty]=kitty [ghostty]=Ghostty [foot]=foot [helix]=Helix
  [neovim]=Neovim [micro]=micro [btop]=btop [vscode]="VS Code"
  [discord]="Discord (Vesktop, Vencord)" [obsidian]=Obsidian [t3code]="T3 Code"
  [claude]="Claude Code" [codex]=Codex [opencode]=OpenCode [pi]=Pi [fcitx5]="Fcitx 5"
)
T3_HOME=${T3CODE_HOME:-$HOME/.t3}
CLAUDE_HOME=${CLAUDE_CONFIG_DIR:-$HOME/.claude}
CODEX_DIR=${CODEX_HOME:-$HOME/.codex}
PI_DIR=$HOME/.pi/agent

die() {
  echo "karchy-themes: $*" >&2
  exit 1
}

have() {
  command -v "$1" >/dev/null 2>&1
}

usage() {
  cat <<'EOF'
Usage: karchy-themes.sh [--theme <theme>] [--apps <app,app,...>] [--nightly]
       karchy-themes.sh update     the same theme and apps, as released now
       karchy-themes.sh remove     karchy's theme out of every app
       karchy-themes.sh list       the themes and apps
EOF
}

# ------------------------------------------------------------------ the themes

# The themes as released, unpacked into $BUNDLE.
work=""
download() {
  local base
  base=${KARCHY_THEMES_URL:-https://github.com/Nulifyer/karchy/releases/download/repo-$channel}
  work=$(mktemp -d)
  trap 'rm -rf "$work"' EXIT
  echo "Getting karchy's themes..."
  if have curl; then
    curl -fsSL "$base/karchy-themes.tar.gz" -o "$work/themes.tar.gz" || die "could not download $base/karchy-themes.tar.gz"
  elif have wget; then
    wget -qO "$work/themes.tar.gz" "$base/karchy-themes.tar.gz" || die "could not download $base/karchy-themes.tar.gz"
  else
    die "needs curl or wget to download the themes"
  fi
  tar -xzf "$work/themes.tar.gz" -C "$work" || die "the download is damaged; run it again"
  BUNDLE=$work/karchy-themes
  [[ -f $BUNDLE/themes.tsv ]] || die "the download has no themes in it"
}

# Theme ids, names and modes from themes.tsv, in THEME_IDS and THEME_NAME.
declare -a THEME_IDS=()
declare -A THEME_NAME=() THEME_MODE=()
read_themes() {
  local id name mode
  while IFS=$'\t' read -r id name mode; do
    THEME_IDS+=("$id")
    THEME_NAME[$id]=$name
    THEME_MODE[$id]=$mode
  done <"$BUNDLE/themes.tsv"
}

# ------------------------------------------------------------- saved choices

saved_theme="" saved_name="" saved_apps=""
read_choices() {
  [[ -f $CHOICES ]] || return 1
  saved_theme=$(sed -n 's/^theme=//p' "$CHOICES")
  saved_name=$(sed -n 's/^name=//p' "$CHOICES")
  saved_apps=$(sed -n 's/^apps=//p' "$CHOICES")
  [[ -n $saved_theme ]]
}

write_choices() {
  mkdir -p "$STATE"
  printf 'theme=%s\nname=%s\napps=%s\nchannel=%s\n' "$1" "${THEME_NAME[$1]}" "$2" "$channel" >"$CHOICES"
}

# A setting the theme replaces, kept the first time so remove puts it back.
remember() {
  mkdir -p "$STATE/previous"
  [[ -f $STATE/previous/$1 ]] || printf '%s\n' "$2" >"$STATE/previous/$1"
}

# What remember kept, in REPLY. Fails when nothing was kept. It stays kept
# until forget, once it is put back.
recall() {
  [[ -f $STATE/previous/$1 ]] || return 1
  REPLY=$(<"$STATE/previous/$1")
}

forget() {
  rm -f "$STATE/previous/$1"
}

# A name for a folder, to remember its settings by.
key_of() {
  printf '%s-%s' "$1" "$(printf '%s' "$2" | cksum | cut -d' ' -f1)"
}

# -------------------------------------------------------------- file helpers

# Copy a theme file into place.
put() {
  mkdir -p "$(dirname "$2")"
  cp "$1" "$2.$MARK-new"
  mv "$2.$MARK-new" "$2"
}

# A config file the app hasn't got is made, and noted, so remove takes it away
# again when nothing but karchy-themes' lines were ever in it.
ensure_file() {
  [[ -f $1 ]] && return 0
  mkdir -p "$(dirname "$1")" "$STATE"
  : >"$1"
  printf '%s\n' "$1" >>"$STATE/created"
}

# The files ensure_file made that hold nothing now (or only "{}", or only
# btop's theme line, which remove puts back) are deleted.
tidy_created() {
  local file rest="" kept
  [[ -f $STATE/created ]] || return 0
  while IFS= read -r file; do
    [[ -f $file ]] || continue
    kept=$(grep -v -e '^[[:space:]]*$' -e '^[[:space:]]*[{}]*[[:space:]]*$' -e '^color_theme = ' "$file" || true)
    if [[ -z $kept ]]; then
      rm -f "$file"
    else
      rest+="$file"$'\n'
    fi
  done < <(awk '!seen[$0]++' "$STATE/created")
  if [[ -n $rest ]]; then
    printf '%s' "$rest" >"$STATE/created"
  else
    rm -f "$STATE/created"
  fi
}

# Write a config file's new text over it, so a linked dotfile stays linked. A
# file whose last line had no newline keeps it that way, so taking the
# theme out gives the file back exactly.
replace_with() {
  if [[ -s $1 && -n $(tail -c 1 "$1") && -s $2 && -z $(tail -c 1 "$2") ]]; then
    head -c -1 "$2" >"$1"
  else
    cat "$2" >"$1"
  fi
  rm -f "$2"
}

# The lines karchy-themes keeps in a config file sit between "<comment>
# karchy-themes begin" and "... end". A begin line with no end after it (the
# end deleted by hand) goes alone, so the person's lines after it stay.
block_remove() {
  local file=$1 comment=$2 tmp
  [[ -f $file ]] && grep -qxF -e "$comment $MARK begin" "$file" || return 0
  tmp=$(mktemp)
  awk -v begin="$comment $MARK begin" -v end="$comment $MARK end" '
    NR == FNR { if ($0 == begin) open = 1; else if (open && $0 == end) closed = 1; next }
    $0 == begin { skip = closed; next }
    skip && $0 == end { skip = 0; next }
    !skip
  ' "$file" "$file" >"$tmp"
  replace_with "$file" "$tmp"
}

# block_add <file> <comment> <top|end> <line>...
block_add() {
  local file=$1 comment=$2 where=$3 tmp
  shift 3
  block_remove "$file" "$comment"
  ensure_file "$file"
  tmp=$(mktemp)
  {
    if [[ $where == end ]]; then
      cat "$file"
      if [[ -s $file && -n $(tail -c 1 "$file") ]]; then echo; fi
    fi
    echo "$comment $MARK begin"
    printf '%s\n' "$@"
    echo "$comment $MARK end"
    if [[ $where == top ]]; then cat "$file"; fi
  } >"$tmp"
  replace_with "$file" "$tmp"
}

# Lines ending in "# karchy-themes" are karchy-themes' own; "# karchy-themes: "
# before a line is one of the person's it turned off.
marked_remove() {
  local file=$1 tmp
  [[ -f $file ]] && grep -q "$MARK" "$file" || return 0
  tmp=$(mktemp)
  awk -v mark="# $MARK" -v off="# $MARK: " '
    substr($0, length($0) - length(mark) + 1) == mark { next }
    index($0, off) == 1 { print substr($0, length(off) + 1); next }
    { print }
  ' "$file" >"$tmp"
  replace_with "$file" "$tmp"
}

# A JSON setting: json_set <file> <key> <JSON value> <name to remember it by>.
# Needs jq unless the file is new. Fails on a file jq can't read (VS Code's
# settings may hold comments).
json_set() {
  local file=$1 key=$2 value=$3 name=$4 tmp
  ensure_file "$file"
  if [[ ! -s $file ]]; then
    remember "$name" null
    printf '{\n  "%s": %s\n}\n' "$key" "$value" >"$file"
    return 0
  fi
  if ! have jq; then
    # As this script wrote it before, without jq.
    grep -qF -e "\"$key\": $value" "$file"
    return
  fi
  tmp=$(mktemp)
  if ! jq -c --arg k "$key" '.[$k]' "$file" >"$tmp" 2>/dev/null; then
    rm -f "$tmp"
    return 1
  fi
  remember "$name" "$(<"$tmp")"
  if jq --indent 2 --arg k "$key" --argjson v "$value" '.[$k] = $v' "$file" >"$tmp"; then
    replace_with "$file" "$tmp"
  else
    rm -f "$tmp"
    return 1
  fi
}

# json_restore <file> <key> <jq test of the value> <name>: the setting json_set
# replaced, put back while the value still passes the test (is karchy's): one
# the person chose since stays.
json_restore() {
  local file=$1 key=$2 ours=$3 name=$4 tmp
  recall "$name" || return 0
  if [[ ! -s $file ]]; then
    forget "$name"
    return 0
  fi
  have jq || return 1
  if ! jq -e --arg k "$key" ".[\$k] | $ours" "$file" >/dev/null 2>&1; then
    # Not karchy's any more, or a file jq can't read.
    jq . "$file" >/dev/null 2>&1 || return 1
    forget "$name"
    return 0
  fi
  tmp=$(mktemp)
  if jq --indent 2 --arg k "$key" --argjson v "$REPLY" 'if $v == null then del(.[$k]) else .[$k] = $v end' "$file" >"$tmp" 2>/dev/null; then
    replace_with "$file" "$tmp"
    forget "$name"
  else
    rm -f "$tmp"
    return 1
  fi
}

# What to tell the person about an app, after the list of themed apps.
declare -a NOTES=()
note() {
  NOTES+=("$1")
}

# Tell running copies of an app to read their config again.
reload() {
  pkill -USR1 -x -u "$(id -u)" "$1" 2>/dev/null || true
}

# ------------------------------------------------------------------ the apps

# Alacritty's version as a number, 14 for 0.14.x; 0 when it can't say.
alacritty_version() {
  local version
  version=$(alacritty --version 2>/dev/null | awk '{ split($2, v, "."); print v[1] * 1000 + v[2] }')
  echo "${version:-0}"
}
found_alacritty() { have alacritty; }
apply_alacritty() {
  local dir=$CONFIG/alacritty conf theme tmp version=0
  conf=$dir/alacritty.toml theme=$dir/karchy-theme.toml
  put "$BUNDLE/$1/alacritty.toml" "$theme"
  have alacritty && version=$(alacritty_version)
  if ((version > 0 && version < 13)); then
    note "Alacritty: this version reads alacritty.yml; Alacritty 0.13 or newer reads karchy's theme."
    return 0
  fi
  ensure_file "$conf"
  grep -qF "'$theme'" "$conf" && return 0
  # Imports load before the config, so its own colours, if any, stay. Since
  # 0.14 the import is general.import; 0.13 has it at the top level. A key
  # before the first table is the top level's, and a dotted key there can't
  # sit beside a [general] table, so the line goes into that table if the
  # config has one.
  tmp=$(mktemp)
  if grep -qE '^[[:space:]]*(general\.)?import[[:space:]]*=[[:space:]]*\[' "$conf"; then
    awk -v path="'$theme', " '
      !done && /^[[:space:]]*(general\.)?import[[:space:]]*=[[:space:]]*\[/ { sub(/\[/, "[" path); done = 1 }
      { print }
    ' "$conf" >"$tmp"
  elif ((version == 13)); then
    { printf 'import = [%s] # %s\n' "'$theme'" "$MARK"; cat "$conf"; } >"$tmp"
  elif grep -qE '^[[:space:]]*\[general\]' "$conf"; then
    awk -v line="import = ['$theme'] # $MARK" '
      { print }
      !done && /^[[:space:]]*\[general\]/ { print line; done = 1 }
    ' "$conf" >"$tmp"
  else
    { printf 'general.import = [%s] # %s\n' "'$theme'" "$MARK"; cat "$conf"; } >"$tmp"
  fi
  replace_with "$conf" "$tmp"
}
remove_alacritty() {
  local dir=$CONFIG/alacritty conf theme tmp
  conf=$dir/alacritty.toml theme=$dir/karchy-theme.toml
  rm -f "$theme"
  [[ -f $conf ]] || return 0
  marked_remove "$conf"
  tmp=$(mktemp)
  awk -v path="'$theme', " '{ i = index($0, path); if (i) $0 = substr($0, 1, i - 1) substr($0, i + length(path)); print }' "$conf" >"$tmp"
  replace_with "$conf" "$tmp"
}

found_kitty() { have kitty; }
apply_kitty() {
  put "$BUNDLE/$1/kitty.conf" "$CONFIG/kitty/karchy-theme.conf"
  block_add "$CONFIG/kitty/kitty.conf" "#" end "include karchy-theme.conf"
  reload kitty
}
remove_kitty() {
  block_remove "$CONFIG/kitty/kitty.conf" "#"
  rm -f "$CONFIG/kitty/karchy-theme.conf"
  reload kitty
}

ghostty_config() {
  if [[ -f $CONFIG/ghostty/config.ghostty ]]; then
    echo "$CONFIG/ghostty/config.ghostty"
  else
    echo "$CONFIG/ghostty/config"
  fi
}
found_ghostty() { have ghostty; }
apply_ghostty() {
  put "$BUNDLE/$1/ghostty.conf" "$CONFIG/ghostty/themes/karchy"
  block_add "$(ghostty_config)" "#" end "theme = karchy"
}
remove_ghostty() {
  block_remove "$(ghostty_config)" "#"
  rm -f "$CONFIG/ghostty/themes/karchy"
}

found_foot() { have foot; }
apply_foot() {
  local theme=$CONFIG/foot/karchy-theme.ini
  put "$BUNDLE/$1/foot.ini" "$theme"
  block_add "$CONFIG/foot/foot.ini" "#" top "include=$theme"
  # foot before 1.22 calls the colours [colors], and later ones only
  # [colors-dark]: the one this foot reads.
  if have foot && ! foot --check-config >/dev/null 2>&1; then
    sed -i 's/^\[colors-dark\]$/[colors]/' "$theme"
    foot --check-config >/dev/null 2>&1 || sed -i 's/^\[colors\]$/[colors-dark]/' "$theme"
  fi
}
remove_foot() {
  block_remove "$CONFIG/foot/foot.ini" "#"
  rm -f "$CONFIG/foot/karchy-theme.ini"
}

found_helix() { have hx || have helix; }
apply_helix() {
  local conf=$CONFIG/helix/config.toml tmp
  put "$BUNDLE/$1/helix.toml" "$CONFIG/helix/themes/karchy.toml"
  ensure_file "$conf"
  # A key before the first table is the top level's: the theme goes first,
  # and one of the person's own is turned off, as TOML allows only one.
  tmp=$(mktemp)
  awk -v mark="# $MARK" '
    BEGIN { print "theme = \"karchy\" " mark }
    /^[[:space:]]*\[/ { table = 1 }
    !table && /^[[:space:]]*theme[[:space:]]*=/ {
      if (substr($0, length($0) - length(mark) + 1) != mark) print mark ": " $0
      next
    }
    { print }
  ' "$conf" >"$tmp"
  replace_with "$conf" "$tmp"
  reload hx
  reload helix
}
remove_helix() {
  marked_remove "$CONFIG/helix/config.toml"
  rm -f "$CONFIG/helix/themes/karchy.toml"
  reload hx
  reload helix
}

neovim_init() {
  if [[ -f $CONFIG/nvim/init.vim && ! -f $CONFIG/nvim/init.lua ]]; then
    echo "$CONFIG/nvim/init.vim"
  else
    echo "$CONFIG/nvim/init.lua"
  fi
}
found_neovim() { have nvim; }
apply_neovim() {
  local init
  put "$BUNDLE/$1/neovim-colors.lua" "$DATA/nvim/site/colors/karchy.lua"
  init=$(neovim_init)
  # Last in the config, so it follows a colour scheme the config sets.
  if [[ $init == *.vim ]]; then
    block_add "$init" '"' end "silent! colorscheme karchy"
  else
    block_add "$init" "--" end 'pcall(vim.cmd.colorscheme, "karchy")'
  fi
}
remove_neovim() {
  local init
  init=$(neovim_init)
  if [[ $init == *.vim ]]; then
    block_remove "$init" '"'
  else
    block_remove "$init" "--"
  fi
  rm -f "$DATA/nvim/site/colors/karchy.lua"
}

found_micro() { have micro; }
apply_micro() {
  put "$BUNDLE/$1/micro.micro" "$CONFIG/micro/colorschemes/karchy.micro"
  json_set "$CONFIG/micro/settings.json" colorscheme '"karchy"' micro ||
    note "micro: set \"colorscheme\": \"karchy\" in $CONFIG/micro/settings.json (installing jq lets this script do it)."
}
remove_micro() {
  json_restore "$CONFIG/micro/settings.json" colorscheme '. == "karchy"' micro ||
    note "micro: set \"colorscheme\" back to the one you use in $CONFIG/micro/settings.json."
  rm -f "$CONFIG/micro/colorschemes/karchy.micro"
}

found_btop() { have btop; }
apply_btop() {
  local conf=$CONFIG/btop/btop.conf tmp
  put "$BUNDLE/$1/btop.theme" "$CONFIG/btop/themes/karchy.theme"
  # btop writes its config again when it closes, which keeps no marks: the
  # theme it had is kept apart.
  ensure_file "$conf"
  remember btop "$(sed -n 's/^color_theme[[:space:]]*=[[:space:]]*//p' "$conf" | head -n 1)"
  tmp=$(mktemp)
  awk '
    /^color_theme[[:space:]]*=/ { if (!done) print "color_theme = \"karchy\""; done = 1; next }
    { print }
    END { if (!done) print "color_theme = \"karchy\"" }
  ' "$conf" >"$tmp"
  replace_with "$conf" "$tmp"
  pgrep -x -u "$(id -u)" btop >/dev/null 2>&1 && note "btop: close it and start it again; it saves its settings when it closes."
  return 0
}
remove_btop() {
  local conf=$CONFIG/btop/btop.conf tmp
  rm -f "$CONFIG/btop/themes/karchy.theme"
  recall btop || REPLY='"Default"'
  [[ -n $REPLY ]] || REPLY='"Default"'
  forget btop
  # Only while the theme is still karchy's: one the person chose since stays.
  [[ -f $conf ]] && grep -qx 'color_theme[[:space:]]*=[[:space:]]*"karchy"' "$conf" || return 0
  tmp=$(mktemp)
  awk -v value="$REPLY" '/^color_theme[[:space:]]*=/ { print "color_theme = " value; next } { print }' "$conf" >"$tmp"
  replace_with "$conf" "$tmp"
}

# VS Code and VSCodium, each with its own settings.
vscode_editors() {
  local cmd
  for cmd in code codium; do
    have "$cmd" && echo "$cmd"
  done
}
# Arch's own build of VS Code (Code - OSS) keeps its settings apart from
# Microsoft's.
vscode_settings() {
  case "$1" in
    code)
      if [[ -d "$CONFIG/Code - OSS" && ! -d $CONFIG/Code ]]; then
        echo "$CONFIG/Code - OSS/User/settings.json"
      else
        echo "$CONFIG/Code/User/settings.json"
      fi
      ;;
    codium) echo "$CONFIG/VSCodium/User/settings.json" ;;
  esac
}
found_vscode() { [[ -n $(vscode_editors) ]]; }
apply_vscode() {
  local cmd label="Karchy ${THEME_NAME[$1]}" any=false
  for cmd in $(vscode_editors); do
    any=true
    "$cmd" --install-extension "$BUNDLE/karchy-themes.vsix" --force >/dev/null 2>&1 || {
      note "VS Code: $cmd could not install the themes."
      continue
    }
    json_set "$(vscode_settings "$cmd")" workbench.colorTheme "\"$label\"" "vscode-$cmd" ||
      note "VS Code: choose \"$label\" in Preferences: Color Theme (its settings hold comments, which this script leaves alone)."
  done
  $any || note "VS Code: its code command isn't on this computer, so the themes weren't installed."
}
remove_vscode() {
  local cmd
  for cmd in $(vscode_editors); do
    json_restore "$(vscode_settings "$cmd")" workbench.colorTheme '(type == "string") and startswith("Karchy ")' "vscode-$cmd" ||
      note "VS Code: choose your colour theme again in Preferences: Color Theme."
    "$cmd" --uninstall-extension nulifyer.karchy-themes >/dev/null 2>&1 || true
  done
}

# Vesktop and Discord with Vencord keep their themes the same way.
discord_dirs() {
  local dir
  for dir in "$CONFIG/vesktop" "$CONFIG/Vencord" "$HOME/.var/app/dev.vencord.Vesktop/config/vesktop"; do
    [[ -d $dir ]] && echo "$dir"
  done
}
found_discord() { [[ -n $(discord_dirs) ]]; }
apply_discord() {
  local dir n=0
  while IFS= read -r dir; do
    [[ -n $dir ]] || continue
    n=$((n + 1))
    put "$BUNDLE/$1/vesktop.css" "$dir/themes/karchy.theme.css"
    json_set "$dir/settings/settings.json" enabledThemes '["karchy.theme.css"]' "$(key_of discord "$dir")" ||
      note "Discord: turn on the Karchy theme in Settings › Vencord › Themes."
  done < <(discord_dirs)
  ((n > 0)) || note "Discord: Vesktop or Vencord hasn't run on this computer, so it has no themes folder yet."
}
remove_discord() {
  local dir
  while IFS= read -r dir; do
    [[ -n $dir ]] || continue
    json_restore "$dir/settings/settings.json" enabledThemes '. == ["karchy.theme.css"]' "$(key_of discord "$dir")" ||
      note "Discord: turn the Karchy theme off in Settings › Vencord › Themes."
    rm -f "$dir/themes/karchy.theme.css"
  done < <(discord_dirs)
}

obsidian_vaults() {
  local list
  for list in "$CONFIG/obsidian/obsidian.json" "$HOME/.var/app/md.obsidian.Obsidian/config/obsidian/obsidian.json"; do
    [[ -f $list ]] || continue
    if have jq; then
      jq -r '.vaults // {} | .[].path' "$list" 2>/dev/null
    else
      grep -o '"path":"[^"]*"' "$list" | sed 's/^"path":"//; s/"$//'
    fi
  done
}
found_obsidian() { [[ -n $(obsidian_vaults) ]]; }
apply_obsidian() {
  local vault theme n=0
  while IFS= read -r vault; do
    [[ -d $vault/.obsidian ]] || continue
    n=$((n + 1))
    theme=$vault/.obsidian/themes/Karchy
    put "$BUNDLE/$1/obsidian.css" "$theme/theme.css"
    printf '{\n  "name": "Karchy",\n  "version": "1.0.0",\n  "minAppVersion": "0.16.0",\n  "author": "karchy"\n}\n' >"$theme/manifest.json"
    json_set "$vault/.obsidian/appearance.json" cssTheme '"Karchy"' "$(key_of obsidian "$vault")" ||
      note "Obsidian: choose the Karchy theme in Settings › Appearance in $vault."
  done < <(obsidian_vaults)
  ((n > 0)) || note "Obsidian: it has no vaults on this computer yet."
}
remove_obsidian() {
  local vault
  while IFS= read -r vault; do
    [[ -d $vault/.obsidian ]] || continue
    json_restore "$vault/.obsidian/appearance.json" cssTheme '. == "Karchy"' "$(key_of obsidian "$vault")" ||
      note "Obsidian: choose another theme in Settings › Appearance in $vault."
    rm -rf "$vault/.obsidian/themes/Karchy"
  done < <(obsidian_vaults)
}

# T3 Code's environment theme, which `t3 theme set` sets; a window keeps one
# picked in its own Settings › Appearance.
t3_theme() {
  t3 theme show 2>/dev/null | sed -n '1s/^Environment theme: "\(.*\)"\.$/\1/p'
}
found_t3code() { have t3 || have t3code || [[ -d $T3_HOME/userdata ]]; }
apply_t3code() {
  put "$BUNDLE/$1/t3code.json" "$T3_HOME/userdata/themes/karchy.json"
  if ! have t3; then
    note "T3 Code: choose Karchy in Settings › Appearance."
    return 0
  fi
  remember t3code "$(t3_theme)"
  t3 theme set karchy >/dev/null 2>&1 || note "T3 Code: choose Karchy in Settings › Appearance."
  if [[ -d $CONFIG/t3code-v2 || -d $CONFIG/t3code ]]; then
    note "T3 Code: a window with a theme of its own keeps it; choose Karchy in its Settings › Appearance."
  fi
  return 0
}
remove_t3code() {
  if have t3 && recall t3code; then
    # Only while the theme is still karchy's: one the person chose since stays.
    if [[ $(t3_theme) == karchy ]]; then
      if [[ -n $REPLY ]]; then
        t3 theme set "$REPLY" >/dev/null 2>&1 || t3 theme clear >/dev/null 2>&1 || true
      else
        t3 theme clear >/dev/null 2>&1 || true
      fi
    fi
    forget t3code
  fi
  rm -f "$T3_HOME/userdata/themes/karchy.json"
}

found_claude() { have claude || [[ -d $CLAUDE_HOME ]]; }
apply_claude() {
  # Claude Code reads its themes folder again when a file changes.
  put "$BUNDLE/$1/claude.json" "$CLAUDE_HOME/themes/karchy.json"
  json_set "$CLAUDE_HOME/settings.json" theme '"custom:karchy"' claude ||
    note "Claude Code: choose Karchy in /theme."
}
remove_claude() {
  json_restore "$CLAUDE_HOME/settings.json" theme '. == "custom:karchy"' claude ||
    note "Claude Code: choose your theme again in /theme."
  rm -f "$CLAUDE_HOME/themes/karchy.json"
}

# Codex's theme is tui.theme in config.toml. The line goes into its [tui]
# table, or a [tui] table of its own at the end; a theme line there already is
# turned off and put back on remove.
found_codex() { have codex || [[ -d $CODEX_DIR ]]; }
apply_codex() {
  local conf=$CODEX_DIR/config.toml tmp
  put "$BUNDLE/$1/codex.tmTheme" "$CODEX_DIR/themes/karchy.tmTheme"
  remove_codex_line
  if [[ -f $conf ]] && grep -qE '^[[:space:]]*tui[[:space:]]*[.=]' "$conf"; then
    # tui as dotted keys or an inline table: a [tui] table can't join it.
    note "Codex: choose karchy in /theme."
  elif [[ -f $conf ]] && grep -qE '^[[:space:]]*\[[[:space:]]*tui[[:space:]]*\]' "$conf"; then
    tmp=$(mktemp)
    awk -v line="theme = \"karchy\" # $MARK" -v off="# $MARK: " '
      /^[[:space:]]*\[/ { intui = ($0 ~ /^[[:space:]]*\[[[:space:]]*tui[[:space:]]*\]/) }
      intui && /^[[:space:]]*theme[[:space:]]*=/ { print off $0; next }
      { print }
      intui && !done && /^[[:space:]]*\[[[:space:]]*tui[[:space:]]*\]/ { print line; done = 1 }
    ' "$conf" >"$tmp"
    replace_with "$conf" "$tmp"
  else
    block_add "$conf" "#" end "[tui]" 'theme = "karchy"'
  fi
}
# karchy-themes' line out of [tui], and the person's put back, unless Codex
# (its /theme) has set another theme since.
remove_codex_line() {
  local conf=$CODEX_DIR/config.toml tmp
  block_remove "$conf" "#"
  [[ -f $conf ]] && grep -q "$MARK" "$conf" || return 0
  tmp=$(mktemp)
  awk -v mark="# $MARK" -v off="# $MARK: " '
    function ours(l) { return substr(l, length(l) - length(mark) + 1) == mark }
    function karchy(l) { return l ~ /^[[:space:]]*theme[[:space:]]*=[[:space:]]*"karchy"/ }
    function plain(l) { sub(/[[:space:]]*# karchy-themes$/, "", l); return l }
    FNR == 1 { intui = 0 }
    /^[[:space:]]*\[/ { intui = ($0 ~ /^[[:space:]]*\[[[:space:]]*tui[[:space:]]*\]/) }
    NR == FNR {
      if (intui && /^[[:space:]]*theme[[:space:]]*=/ && !(ours($0) && karchy($0))) other = 1
      next
    }
    ours($0) { if (!karchy($0)) print plain($0); next }
    index($0, off) == 1 { if (!other) print substr($0, length(off) + 1); next }
    { print }
  ' "$conf" "$conf" >"$tmp"
  replace_with "$conf" "$tmp"
}
remove_codex() {
  remove_codex_line
  rm -f "$CODEX_DIR/themes/karchy.tmTheme"
}

# OpenCode 2 keeps its theme in cli.json, as {name, mode}; OpenCode 1 in
# tui.json, as a name.
opencode_major() {
  if have opencode; then
    opencode --version 2>/dev/null | grep -oE '[0-9]+' | head -n 1
  elif [[ -f $CONFIG/opencode/tui.json && ! -f $CONFIG/opencode/cli.json ]]; then
    echo 1
  else
    echo 2
  fi
}
found_opencode() { have opencode || [[ -d $CONFIG/opencode ]]; }
apply_opencode() {
  local major
  put "$BUNDLE/$1/opencode.json" "$CONFIG/opencode/themes/karchy.json"
  major=$(opencode_major)
  if ((${major:-2} < 2)); then
    json_set "$CONFIG/opencode/tui.json" theme '"karchy"' opencode-tui ||
      note "OpenCode: choose karchy in /theme."
  else
    json_set "$CONFIG/opencode/cli.json" theme "{\"name\": \"karchy\", \"mode\": \"${THEME_MODE[$1]}\"}" opencode-cli ||
      note "OpenCode: choose karchy in /themes."
  fi
  # An open OpenCode reads its themes again.
  pkill -USR2 -x -u "$(id -u)" opencode 2>/dev/null || true
}
remove_opencode() {
  json_restore "$CONFIG/opencode/cli.json" theme '(type == "object") and .name == "karchy"' opencode-cli ||
    note "OpenCode: choose your theme again in /themes."
  json_restore "$CONFIG/opencode/tui.json" theme '. == "karchy"' opencode-tui ||
    note "OpenCode: choose your theme again in /theme."
  rm -f "$CONFIG/opencode/themes/karchy.json"
}

found_pi() { have pi || [[ -d $PI_DIR ]]; }
apply_pi() {
  put "$BUNDLE/$1/pi.json" "$PI_DIR/themes/karchy-system.json"
  json_set "$PI_DIR/settings.json" theme '"karchy-system"' pi ||
    note "Pi: choose karchy-system in /settings › Theme."
}
remove_pi() {
  json_restore "$PI_DIR/settings.json" theme '. == "karchy-system"' pi ||
    note "Pi: choose your theme again in /settings › Theme."
  rm -f "$PI_DIR/themes/karchy-system.json"
}

# Fcitx 5's candidate window. Its classic UI names the theme in
# classicui.conf, which Fcitx writes again when its settings are saved, so the
# theme it had is kept apart, as btop's is.
found_fcitx5() { have fcitx5; }
apply_fcitx5() {
  local dir=$DATA/fcitx5/themes/karchy conf=$CONFIG/fcitx5/conf/classicui.conf glyph tmp
  put "$BUNDLE/$1/fcitx5-theme.conf" "$dir/theme.conf"
  # The theme's arrows and radio buttons are Fcitx's own.
  for glyph in /usr/share/fcitx5/themes/default/*.svg; do
    if [[ -f $glyph ]]; then cp "$glyph" "$dir/"; fi
  done
  ensure_file "$conf"
  remember fcitx5 "$(sed -n 's/^Theme=//p' "$conf" | head -n 1)"
  tmp=$(mktemp)
  awk '
    /^Theme=/ { if (!done) print "Theme=karchy"; done = 1; next }
    { print }
    END { if (!done) print "Theme=karchy" }
  ' "$conf" >"$tmp"
  replace_with "$conf" "$tmp"
  fcitx5_reload
}
remove_fcitx5() {
  local conf=$CONFIG/fcitx5/conf/classicui.conf tmp
  rm -rf "$DATA/fcitx5/themes/karchy"
  recall fcitx5 || REPLY=""
  forget fcitx5
  [[ -f $conf ]] && grep -qx 'Theme=karchy' "$conf" || return 0
  tmp=$(mktemp)
  awk -v value="$REPLY" '/^Theme=/ { if (value != "") print "Theme=" value; next } { print }' "$conf" >"$tmp"
  replace_with "$conf" "$tmp"
  fcitx5_reload
}
# A running Fcitx reads its classic UI's settings again; one that isn't
# running isn't started.
fcitx5_reload() {
  have busctl || return 0
  busctl --user --auto-start=no call org.fcitx.Fcitx5 /controller org.fcitx.Fcitx.Controller1 \
    ReloadAddonConfig s classicui >/dev/null 2>&1 || true
}

# ------------------------------------------------------------------- prompts

# One answer from the person, read from the terminal even when the script
# itself came through a pipe. Ctrl+D ends the script.
tty_open=false
ask() {
  local answer
  if [[ $tty_open == false ]]; then
    { exec 3</dev/tty; } 2>/dev/null || die "needs a terminal to ask; give it --theme and --apps"
    tty_open=true
  fi
  if ! read -r -u 3 -p "$1" answer; then
    echo >&2
    exit 130
  fi
  REPLY=$answer
}

# How this terminal can draw a theme's colours, in COLOR: truecolor, 256 or
# none. NO_COLOR leaves them out. So does output that isn't a terminal, or a
# terminal that doesn't say it has them, unless KARCHY_THEMES_COLOR says it
# for the terminal.
COLOR=none
CSI=$'\033['
color_mode() {
  COLOR=none
  [[ -z ${NO_COLOR:-} ]] || return 0
  case "${KARCHY_THEMES_COLOR:-}" in
    truecolor | 256 | none)
      COLOR=$KARCHY_THEMES_COLOR
      return 0
      ;;
  esac
  [[ -t 1 ]] || return 0
  case "${COLORTERM:-}" in
    truecolor | 24bit)
      COLOR=truecolor
      return 0
      ;;
  esac
  case "${TERM:-}" in
    *-direct | xterm-kitty | alacritty* | foot* | xterm-ghostty | wezterm*) COLOR=truecolor ;;
    *256color*) COLOR=256 ;;
  esac
}

# Each theme's colours from its colors.tsv, in PALETTE["<id> <colour>"]. A
# download without the colours the list and the sample draw turns colour off.
declare -A PALETTE=()
read_colours() {
  local id key value
  [[ $COLOR != none ]] || return 0
  for id in "${THEME_IDS[@]}"; do
    if [[ ! -f $BUNDLE/$id/colors.tsv ]]; then
      COLOR=none
      return 0
    fi
    while IFS=$'\t' read -r key value; do
      if [[ $value =~ ^#[0-9a-fA-F]{6}$ ]]; then PALETTE["$id $key"]=$value; fi
    done <"$BUNDLE/$id/colors.tsv"
    for key in background foreground accent lighter_background muted dark_foreground color{0..15} \
      code_keyword code_function code_string code_operator code_value; do
      if [[ -z ${PALETTE["$id $key"]:-} ]]; then
        COLOR=none
        return 0
      fi
    done
  done
}

# The escape sequence that sets a colour, in REPLY: paint 38 '#81a1c1' for
# text, 48 for the background. With 256 colours it is the nearest of them.
paint() {
  local r=$((16#${2:1:2})) g=$((16#${2:3:2})) b=$((16#${2:5:2}))
  local qr qg qb cr cg cb grey level near_cube near_grey
  if [[ $COLOR == truecolor ]]; then
    REPLY="${CSI}$1;2;$r;$g;${b}m"
    return 0
  fi
  # The nearest of the 6x6x6 colours (each part 0, 95, 135, 175, 215 or 255)
  # or of the 24 greys (8, 18, ... 238), whichever is closer.
  qr=$((r < 48 ? 0 : r < 115 ? 1 : (r - 35) / 40))
  qg=$((g < 48 ? 0 : g < 115 ? 1 : (g - 35) / 40))
  qb=$((b < 48 ? 0 : b < 115 ? 1 : (b - 35) / 40))
  cr=$((qr ? 55 + 40 * qr : 0)) cg=$((qg ? 55 + 40 * qg : 0)) cb=$((qb ? 55 + 40 * qb : 0))
  grey=$(((r + g + b) / 3))
  grey=$((grey > 238 ? 23 : grey < 13 ? 0 : (grey - 3) / 10))
  level=$((8 + 10 * grey))
  near_cube=$(((cr - r) * (cr - r) + (cg - g) * (cg - g) + (cb - b) * (cb - b)))
  near_grey=$(((level - r) * (level - r) + (level - g) * (level - g) + (level - b) * (level - b)))
  if ((near_grey < near_cube)); then
    REPLY="${CSI}$1;5;$((232 + grey))m"
  else
    REPLY="${CSI}$1;5;$((16 + 36 * qr + 6 * qg + qb))m"
  fi
}

# A theme at a glance, in REPLY, 11 characters wide: its text on its
# background, then its accent, red, yellow, green, cyan, blue and magenta.
SWATCH_WIDTH=11
swatch() {
  local id=$1 key out
  paint 48 "${PALETTE["$id background"]}"
  out=$REPLY
  paint 38 "${PALETTE["$id foreground"]}"
  out+="$REPLY Aa "
  for key in accent color1 color3 color2 color6 color4 color5; do
    paint 48 "${PALETTE["$id $key"]}"
    out+="$REPLY "
  done
  REPLY="$out${CSI}0m"
}

# One line of the sample: sample_line <theme> <background> <colour> <text>...,
# filled out to the sample's width.
SAMPLE_WIDTH=40
sample_line() {
  local id=$1 out len=0
  paint 48 "${PALETTE["$id $2"]}"
  out=$REPLY
  shift 2
  while (($# > 1)); do
    paint 38 "${PALETTE["$id $1"]}"
    out+="$REPLY$2"
    len=$((len + ${#2}))
    shift 2
  done
  printf '  %s%*s%s\n' "$out" "$((SAMPLE_WIDTH - len))" "" "${CSI}0m"
}

# A theme as its apps show it: a few lines of code coloured as VS Code colours
# them, an editor's status line, and the 16 colours a terminal gets.
sample() {
  local id=$1 out n
  echo
  sample_line "$id" background muted "  1 " muted "# Say hello to someone"
  sample_line "$id" background muted "  2 " code_keyword "def " code_function "greet" dark_foreground "(" foreground "name" dark_foreground "):"
  sample_line "$id" background muted "  3 " code_keyword "    return " code_string '"Hello, "' code_operator " + " foreground "name"
  sample_line "$id" lighter_background foreground "  4 " code_function "print" dark_foreground "(" code_function "greet" dark_foreground "(" \
    code_string '"karchy"' dark_foreground "), " code_value "42" dark_foreground ")"
  paint 48 "${PALETTE["$id color4"]}"
  out=$REPLY
  paint 38 "${PALETTE["$id background"]}"
  out+="$REPLY${CSI}1m NORMAL ${CSI}22m"
  paint 48 "${PALETTE["$id foreground"]}"
  out+="$REPLY hello.py"
  printf '  %s%*s%s\n' "$out" "$((SAMPLE_WIDTH - 17))" "" "${CSI}0m"
  paint 48 "${PALETTE["$id background"]}"
  out="$REPLY    "
  for n in {0..15}; do
    paint 48 "${PALETTE["$id color$n"]}"
    out+="$REPLY  "
  done
  paint 48 "${PALETTE["$id background"]}"
  printf '  %s%s%*s%s\n' "$out" "$REPLY" "$((SAMPLE_WIDTH - 36))" "" "${CSI}0m"
}

# The numbered list of LABELS in columns, each label after its LEADS entry
# (LEAD_WIDTH characters as the terminal shows it) when there is one.
declare -a LABELS=() LEADS=()
LEAD_WIDTH=0
columns() {
  local n=${#LABELS[@]} cols rows r c i line cell item width=0 screen
  # Each column as wide as the longest name, so every name lines up, and as
  # many columns (up to 3) as the terminal has room for.
  for item in "${LABELS[@]}"; do
    ((${#item} > width)) && width=${#item}
  done
  screen=$(stty size </dev/tty 2>/dev/null | cut -d' ' -f2)
  [[ $screen =~ ^[0-9]+$ && $screen -gt 0 ]] || screen=80
  cols=$((screen / (width + LEAD_WIDTH + 5)))
  ((cols > 3)) && cols=3
  ((cols < 1)) && cols=1
  rows=$(((n + cols - 1) / cols))
  for ((r = 0; r < rows; r++)); do
    line=""
    for ((c = 0; c < cols; c++)); do
      i=$((c * rows + r))
      ((i < n)) || continue
      printf -v cell '%3d %s%-*s ' "$((i + 1))" "${LEADS[$i]:-}" "$width" "${LABELS[$i]}"
      line+=$cell
    done
    echo "${line%"${line##*[! ]}"}"
  done
}

# The themes to choose from. In colour each has its colours before its name,
# which show a light theme as the word does without them.
show_themes() {
  local id
  LABELS=() LEADS=() LEAD_WIDTH=0
  for id in "${THEME_IDS[@]}"; do
    if [[ $COLOR != none ]]; then
      swatch "$id"
      LEADS+=("$REPLY ")
      LABELS+=("${THEME_NAME[$id]}")
    elif [[ ${THEME_MODE[$id]} == light ]]; then
      LABELS+=("${THEME_NAME[$id]} (light)")
    else
      LABELS+=("${THEME_NAME[$id]}")
    fi
  done
  [[ $COLOR == none ]] || LEAD_WIDTH=$((SWATCH_WIDTH + 1))
  echo
  echo "Themes (pictures of each: https://github.com/Nulifyer/karchy/tree/main/themes)"
  columns
}

# The theme the person chooses, in REPLY. In colour the theme is shown in a
# sample first, to use or to go back from; nothing is written until then.
choose_theme() {
  local id
  color_mode
  read_colours
  show_themes
  while true; do
    ask "Theme: "
    if [[ $REPLY =~ ^[0-9]+$ ]] && ((10#$REPLY >= 1 && 10#$REPLY <= ${#THEME_IDS[@]})); then
      id=${THEME_IDS[$((10#$REPLY - 1))]}
    elif [[ -n $REPLY && -n ${THEME_NAME[$REPLY]:-} ]]; then
      id=$REPLY
    else
      echo "Type the theme's number."
      continue
    fi
    if [[ $COLOR == none ]]; then
      REPLY=$id
      return
    fi
    sample "$id"
    while true; do
      ask "Use ${THEME_NAME[$id]}? [Y/n]: "
      case "${REPLY,,}" in
        "" | y | yes)
          REPLY=$id
          return
          ;;
        n | no)
          show_themes
          break
          ;;
        *) echo "Type y or n." ;;
      esac
    done
  done
}

choose_apps() {
  local -a found=() picked=()
  local app i n word
  echo
  echo "Apps (* is on this computer)"
  i=0
  for app in "${APPS[@]}"; do
    i=$((i + 1))
    if "found_$app"; then
      found+=("$app")
      printf ' * %2d %s\n' "$i" "${APP_NAME[$app]}"
    else
      printf '   %2d %s\n' "$i" "${APP_NAME[$app]}"
    fi
  done
  while true; do
    ask "Apps (numbers like 1 3 5; Enter for the ones with *): "
    picked=()
    if [[ -z $REPLY ]]; then
      picked=("${found[@]}")
    else
      for word in ${REPLY//,/ }; do
        if [[ $word =~ ^[0-9]+$ ]] && ((word >= 1 && word <= ${#APPS[@]})); then
          picked+=("${APPS[$((word - 1))]}")
        else
          picked=()
          break
        fi
      done
    fi
    n=${#picked[@]}
    ((n > 0)) && break
    if [[ -z $REPLY ]]; then
      echo "None of these apps is on this computer; type the numbers of the ones to theme."
    else
      echo "Type the apps' numbers, with spaces between them."
    fi
  done
  REPLY=$(printf '%s\n' "${picked[@]}" | awk '!seen[$0]++' | tr '\n' ' ')
  REPLY=${REPLY% }
}

# ------------------------------------------------------------------- actions

# "kitty helix" -> "kitty, Helix"
app_names() {
  local app names=""
  for app in $1; do
    names+="${names:+, }${APP_NAME[$app]:-$app}"
  done
  printf '%s' "$names"
}

valid_app() {
  local app
  for app in "${APPS[@]}"; do
    [[ $app == "$1" ]] && return 0
  done
  return 1
}

# apply <theme> <apps>, taking the theme out of apps it had before and
# doesn't have now.
apply() {
  local theme=$1 apps=$2 app
  [[ -n $theme && -n ${THEME_NAME[$theme]:-} ]] || die "there is no theme \"$theme\"; karchy-themes.sh list shows them"
  for app in $apps; do
    valid_app "$app" || die "there is no app \"$app\"; karchy-themes.sh list shows them"
  done
  for app in $saved_apps; do
    if [[ " $apps " != *" $app "* ]] && valid_app "$app"; then "remove_$app"; fi
  done
  tidy_created
  # Noted before any app is touched, so remove finds every one even when one
  # stops this run partway.
  write_choices "$theme" "$apps"
  echo
  echo "Karchy's ${THEME_NAME[$theme]} theme in:"
  for app in $apps; do
    "apply_$app" "$theme"
    echo "  ${APP_NAME[$app]}"
  done
  for app in "${NOTES[@]}"; do
    echo "$app"
  done
  echo "Apps that are open take it when they start again. Run this again to update the theme."
}

remove_all() {
  local app
  read_choices || { echo "No app here has a karchy theme."; return 0; }
  for app in $saved_apps; do
    if valid_app "$app"; then "remove_$app"; fi
  done
  tidy_created
  rm -f "$CHOICES"
  rmdir "$STATE/previous" "$STATE" 2>/dev/null || true
  echo "Karchy's theme is out of: $(app_names "$saved_apps")."
  for app in "${NOTES[@]}"; do
    echo "$app"
  done
}

list() {
  local id app
  download
  read_themes
  echo "Themes:"
  for id in "${THEME_IDS[@]}"; do
    printf '  %-22s %s\n' "$id" "${THEME_NAME[$id]}"
  done
  echo "Apps:"
  for app in "${APPS[@]}"; do
    printf '  %-22s %s\n' "$app" "${APP_NAME[$app]}"
  done
}

# ---------------------------------------------------------------------- main

channel=$released theme="" apps="" action=""
while (($# > 0)); do
  case "$1" in
    --theme) theme=${2:-}; shift 2 || die "--theme needs a theme" ;;
    --apps) apps=${2//,/ }; shift 2 || die "--apps needs apps" ;;
    --nightly) channel=nightly; shift ;;
    update | remove | list) action=$1; shift ;;
    -h | --help) usage; exit 0 ;;
    *) usage >&2; exit 2 ;;
  esac
done

if [[ -d /usr/share/karchy && -z ${KARCHY_THEMES_ANYWHERE:-} ]]; then
  echo "karchy themes its apps itself: choose a theme in Settings › Appearance."
  exit 0
fi

read_choices || true

case "$action" in
  list) list; exit 0 ;;
  remove) remove_all; exit 0 ;;
  update)
    [[ -n $saved_theme ]] || die "no app here has a karchy theme; run it without update to choose one"
    download
    read_themes
    apply "$saved_theme" "$saved_apps"
    exit 0
    ;;
esac

# Run with nothing: the theme it has can be updated, changed or removed.
if [[ -z $theme && -z $apps && -n $saved_theme ]]; then
  echo "Karchy's ${saved_name:-$saved_theme} theme is in: $(app_names "$saved_apps")."
  echo "  1 Update it"
  echo "  2 Choose another theme or other apps"
  echo "  3 Remove it"
  while true; do
    ask "Choice [1]: "
    case "$REPLY" in
      "" | 1)
        download
        read_themes
        apply "$saved_theme" "$saved_apps"
        exit 0
        ;;
      2) break ;;
      3) remove_all; exit 0 ;;
      *) echo "Type 1, 2 or 3." ;;
    esac
  done
fi

download
read_themes
if [[ -z $theme ]]; then
  choose_theme
  theme=$REPLY
fi
if [[ -z $apps ]]; then
  choose_apps
  apps=$REPLY
fi
apply "$theme" "$apps"
