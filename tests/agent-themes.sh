#!/bin/bash
# The OpenCode and Codex themes, in a made-up home:
#  - every theme renders default/themed/opencode.json.tpl to an OpenCode theme
#    with every colour OpenCode reads, each a colour, a defs name or "none",
#    and default/themed/codex.tmTheme.tpl to a TextMate theme with Codex's own
#    scopes, both with no placeholder left
#  - karchy-theme-set-opencode and karchy-theme-set-codex leave a machine
#    without the app alone, write the theme where the app's folder or command
#    is, follow XDG_CONFIG_HOME and CODEX_HOME, rewrite it at a theme change and
#    change nothing on a second run; an open OpenCode is told to reload
#  - a theme switch and Quick install run both
# Usage: tests/agent-themes.sh [repo root]
set -uo pipefail
root=$(realpath "${1:-.}")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
pass=0 failures=0
check() { if [[ $2 == "$3" ]]; then pass=$((pass + 1)); else failures=$((failures + 1)); echo "FAIL: $1: got [$2] want [$3]"; fi; }

export KARCHY_PATH=$root
unset XDG_CONFIG_HOME CODEX_HOME

# Stand-ins: no glass tint, OpenCode running only where a test says so, and a
# signal recorded instead of sent. The apps' commands only where a test
# installs them.
mkdir -p "$tmp/bin" "$tmp/apps"
printf '#!/bin/bash\nexit 0\n' >"$tmp/bin/karchy-theme-set-glass"
# pkill as it answers: 1 with no such process.
# shellcheck disable=SC2016  # $HOME is for the stand-in to expand
printf '#!/bin/bash\n[[ -f $HOME/opencode-is-running ]] || exit 1\necho "$*" >>"$HOME/signals"\n' >"$tmp/bin/pkill"
printf '#!/bin/bash\nexit 0\n' >"$tmp/apps/opencode"
printf '#!/bin/bash\nexit 0\n' >"$tmp/apps/codex"
chmod +x "$tmp/bin"/* "$tmp/apps"/*
base_path=$tmp/bin:$root/bin:/usr/bin:/bin
export PATH=$base_path
# What the helpers run, without an OpenCode or Codex this computer may have.
mkdir -p "$tmp/sys"
for cmd in bash cmp cp dirname mkdir mktemp mv; do
  ln -s "$(command -v "$cmd")" "$tmp/sys/$cmd"
done
bare_path=$tmp/bin:$root/bin:$tmp/sys

# A home with one theme applied the way karchy-theme-set stages it.
new_home() {
  export HOME=$tmp/home-$1
  rm -rf "$HOME"
  mkdir -p "$HOME"
  apply_theme "$2"
}
apply_theme() {
  rm -rf "$HOME/.local/state/karchy/current/theme"
  mkdir -p "$HOME/.local/state/karchy/current/next-theme"
  cp -RL "$root/themes/$1/"* "$HOME/.local/state/karchy/current/next-theme/"
  karchy-theme-set-templates
  mv "$HOME/.local/state/karchy/current/next-theme" "$HOME/.local/state/karchy/current/theme"
}
current() { echo "$HOME/.local/state/karchy/current/theme/$1"; }
snapshot() { find "$HOME" -printf '%p %s %T@ %l\n' | sort; }

# Every colour OpenCode's first theme format has (OpenCode 2 converts it).
opencode_keys="accent background backgroundElement backgroundPanel border borderActive borderSubtle diffAdded diffAddedBg diffAddedLineNumberBg diffContext diffContextBg diffHighlightAdded diffHighlightRemoved diffHunkHeader diffLineNumber diffRemoved diffRemovedBg diffRemovedLineNumberBg error info markdownBlockQuote markdownCode markdownCodeBlock markdownEmph markdownHeading markdownHorizontalRule markdownImage markdownImageText markdownLink markdownLinkText markdownListEnumeration markdownListItem markdownStrong markdownText primary secondary success syntaxComment syntaxFunction syntaxKeyword syntaxNumber syntaxOperator syntaxPunctuation syntaxString syntaxType syntaxVariable text textMuted warning"
codex_scopes="codex.accent codex.danger codex.info codex.secondary codex.success codex.warning"

# ---- the templates, for every theme -----------------------------------------
for dir in "$root"/themes/*/; do
  name=$(basename "$dir")
  new_home render "$name"
  json=$(current opencode.json)
  tm=$(current codex.tmTheme)
  check "$name: no placeholder is left" "$(cat "$json" "$tm" | grep -c '{{')" "0"
  check "$name: OpenCode has every colour" "$(jq -r '.theme | keys | join(" ")' "$json" 2>/dev/null)" "$(tr ' ' '\n' <<<"$opencode_keys" | LC_ALL=C sort | paste -sd' ')"
  check "$name: each OpenCode colour is one" "$(jq -r '. as $t | [.theme[], .defs[]] | map(select(test("^#[0-9a-fA-F]{6}$") or . == "none" or ($t.defs[.] != null) | not)) | length' "$json" 2>/dev/null)" "0"
  check "$name: Codex's theme is a TextMate theme" "$(python3 -I - "$tm" <<'EOF'
import plistlib, re, sys
theme = plistlib.load(open(sys.argv[1], "rb"))
rules = theme["settings"]
colours = [v for r in rules for k, v in r["settings"].items() if k != "fontStyle"]
bad = [c for c in colours if not re.fullmatch(r"#[0-9a-fA-F]{6}", c)]
scopes = sorted(s.strip() for r in rules for s in r.get("scope", "").split(",") if s.strip().startswith("codex."))
print(theme["name"], "global" if "scope" not in rules[0] else "no-global", len(bad), " ".join(scopes))
EOF
)" "Karchy global 0 $codex_scopes"
done

# ---- OpenCode -----------------------------------------------------------------
opencode_theme() { echo "${XDG_CONFIG_HOME:-$HOME/.config}/opencode/themes/karchy.json"; }

new_home oc-absent nulifyer
before=$(snapshot)
PATH=$bare_path karchy-theme-set-opencode
check "OpenCode: without it, nothing is written" "$(snapshot)" "$before"

new_home oc-installed nulifyer
PATH=$tmp/apps:$bare_path karchy-theme-set-opencode
check "OpenCode: installed, the theme is in place" "$(cmp -s "$(opencode_theme)" "$(current opencode.json)" && echo same)" "same"
check "OpenCode: nothing else is written" "$(cd "$HOME/.config/opencode" && find . -type f | paste -sd' ')" "./themes/karchy.json"
check "OpenCode: closed, no signal" "$(cat "$HOME/signals" 2>/dev/null)" ""
# One that closes between a look and the signal is no failure either: there
# is no look, and pkill's "no such process" counts as nothing to reload. The
# terminals' reloader answers the same way.
check "OpenCode: closed, the reload is not a failure" "$(karchy-restart-opencode; echo $?)" "0"
check "terminals: none running, the reload is not a failure" "$(karchy-restart-terminal; echo $?)" "0"
touch "$HOME/opencode-is-running"
before=$(snapshot)
PATH=$tmp/apps:$bare_path karchy-theme-set-opencode
check "OpenCode: a second run changes nothing" "$(snapshot | grep -v "^$HOME \\|/signals \\|/opencode-is-running ")" "$(grep -v "^$HOME \\|/signals \\|/opencode-is-running " <<<"$before")"
check "OpenCode: an open one reloads its themes, by its exact name" "$(cat "$HOME/signals")" "-SIGUSR2 -x opencode"
apply_theme catppuccin-latte
karchy-theme-set-opencode
check "OpenCode: a theme change rewrites it" "$(jq -r .theme.text "$(opencode_theme)")" "$(jq -r .theme.text "$(current opencode.json)")"
check "OpenCode: and it is the new theme's" "$(cmp -s "$(opencode_theme)" "$(current opencode.json)" && echo same)" "same"

new_home oc-config nulifyer
mkdir -p "$HOME/.config/opencode"
karchy-theme-set-opencode
check "OpenCode: its folder alone is enough" "$([[ -f $(opencode_theme) ]] && echo yes)" "yes"

new_home oc-xdg nulifyer
export XDG_CONFIG_HOME=$HOME/xdg
mkdir -p "$XDG_CONFIG_HOME/opencode"
karchy-theme-set-opencode
check "OpenCode: XDG_CONFIG_HOME is followed" "$([[ -f $HOME/xdg/opencode/themes/karchy.json && ! -e $HOME/.config ]] && echo yes)" "yes"
unset XDG_CONFIG_HOME

# ---- Codex --------------------------------------------------------------------
codex_theme() { echo "${CODEX_HOME:-$HOME/.codex}/themes/karchy.tmTheme"; }

new_home cx-absent nulifyer
before=$(snapshot)
PATH=$bare_path karchy-theme-set-codex
check "Codex: without it, nothing is written" "$(snapshot)" "$before"

new_home cx-installed nulifyer
PATH=$tmp/apps:$bare_path karchy-theme-set-codex
check "Codex: installed, the theme is in place" "$(cmp -s "$(codex_theme)" "$(current codex.tmTheme)" && echo same)" "same"
check "Codex: nothing else is written" "$(cd "$HOME/.codex" && find . -type f | paste -sd' ')" "./themes/karchy.tmTheme"
before=$(snapshot)
PATH=$tmp/apps:$bare_path karchy-theme-set-codex
check "Codex: a second run changes nothing" "$(snapshot)" "$before"
apply_theme catppuccin-latte
karchy-theme-set-codex
check "Codex: a theme change rewrites it" "$(cmp -s "$(codex_theme)" "$(current codex.tmTheme)" && echo same)" "same"

new_home cx-home nulifyer
export CODEX_HOME=$HOME/codex-home
mkdir -p "$CODEX_HOME"
karchy-theme-set-codex
check "Codex: CODEX_HOME is followed" "$([[ -f $HOME/codex-home/themes/karchy.tmTheme && ! -e $HOME/.codex ]] && echo yes)" "yes"
unset CODEX_HOME

# ---- who runs them ------------------------------------------------------------
for app in opencode codex; do
  check "a theme change runs the $app one" "$(grep -c "^  karchy-theme-set-$app\$" "$root/bin/karchy-theme-set")" "1"
  check "Quick install runs the $app one after an install" "$(grep -c "karchy-theme-set-$app" "$root/bin/karchy-quick-install")" "1"
done

echo "passed: $pass, failed: $failures"
(( failures == 0 ))
