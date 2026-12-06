#!/bin/bash
# The logo's two colours in a terminal (D-213). logo.txt and logo-mark.txt
# mark them as fastfetch's logo files do: $1 before the stem, $2 before the
# rest. Everything that prints the files turns the markers into colours and
# leaves them out of the logo's width: karchy-show-logo, the boot screen
# behind the disk-password prompt, the installer's header. fastfetch reads
# the markers itself, with the two colours karchy's config names.
# Usage: tests/logo-colors.sh [checkout]   (default: this checkout)
root=${1:-$(cd "$(dirname "$0")/.." && pwd)}
fails=0
ok() { echo "ok   $1"; }
bad() { echo "FAIL $1"; fails=1; }
check() {
  local name=$1 want=$2 got=$3
  if [[ $got == "$want" ]]; then ok "$name"; else bad "$name: got [$got], want [$want]"; fi
}

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export LANG=C.UTF-8 LC_ALL=C.UTF-8
esc=$'\033'

# What a terminal would show: no escape sequences, no carriage returns.
plain() { sed -E "s/$esc\\[[0-9;?]*[A-Za-z]//g; s/$esc\\]P[0-9a-f]{7}//g; s/\r//g"; }
# The widest line, in characters.
widest() { awk '{ if (length($0) > w) w = length($0) } END { print w + 0 }'; }

# --- the files ---------------------------------------------------------------
# Every line starts with the stem ($1) and has the rest ($2) once: a reader
# needs no colour carried over from the line before.
for file in logo.txt logo-mark.txt; do
  if grep -qvE '^\$1█+\$2[^$]*$' "$root/$file"; then
    bad "$file: every line is \$1, the stem, \$2, the rest"
  else
    ok "$file: every line is \$1, the stem, \$2, the rest"
  fi
done
wordmark_cols=$(sed 's/\$[1-9]//g' "$root/logo.txt" | widest)
mark_cols=$(sed 's/\$[1-9]//g' "$root/logo-mark.txt" | widest)
wordmark_first=$(sed -n '1{s/\$[1-9]//g;p}' "$root/logo.txt")
mark_first=$(sed -n '1{s/\$[1-9]//g;p}' "$root/logo-mark.txt")

# --- karchy-show-logo ----------------------------------------------------------
mkdir -p "$work/bin" "$work/home/.local/state/karchy/current/theme"
cat >"$work/bin/tput" <<'STUB'
#!/bin/bash
[[ $1 == cols ]] && echo "${TEST_COLS:-100}"
STUB
cat >"$work/bin/clear" <<'STUB'
#!/bin/bash
STUB
chmod +x "$work/bin/tput" "$work/bin/clear"
show() { HOME=$work/home KARCHY_PATH=$root PATH=$work/bin:$PATH TEST_COLS=$1 bash "$root/bin/karchy-show-logo"; }

out=$(show 100)
check "show-logo: no marker is printed" "" "$(grep -o '\$[1-9]' <<<"$out" | head -n 1)"
check "show-logo: the wordmark where it fits" "$wordmark_first" "$(plain <<<"$out" | sed -n 2p)"
check "show-logo: without a theme, the terminal's yellow and its text colour" \
  "${esc}[33m████${esc}[39m" "$(sed -n 2p <<<"$out" | grep -o "^${esc}\[33m█*${esc}\[39m")"
check "show-logo: the wordmark at exactly its width" "$wordmark_first" "$(show "$wordmark_cols" | plain | sed -n 2p)"
check "show-logo: the mark in a narrower terminal" "$mark_first" "$(show $((wordmark_cols - 1)) | plain | sed -n 2p)"

printf 'accent = "#89b4fa"\nbackground = "#1e1e2e"\nforeground = "#cdd6f4"\n' \
  >"$work/home/.local/state/karchy/current/theme/colors.toml"
check "show-logo: the theme's accent and foreground" \
  "${esc}[38;2;137;180;250m████${esc}[38;2;205;214;244m" \
  "$(show 100 | sed -n 2p | grep -o "^${esc}\[38;2;137;180;250m█*${esc}\[38;2;205;214;244m")"

# --- the boot screen -----------------------------------------------------------
# It only draws on a console, so it gets a pty of a known size (script), and
# stand-ins for what it asks of systemd.
for name in systemctl udevadm; do
  printf '#!/bin/bash\nexit 0\n' >"$work/bin/$name"
  chmod +x "$work/bin/$name"
done
banner() {
  PATH=$work/bin:$PATH KARCHY_BANNER_LOGO=$root/logo.txt KARCHY_BANNER_MARK=$root/logo-mark.txt \
    KARCHY_BANNER_PLYMOUTH=$work/no-plymouth script -qec \
    "stty rows $1 cols $2; KARCHY_BANNER_CONSOLE=/dev/tty bash '$root/system/boot-screen/boot-banner'" /dev/null
}
if command -v script >/dev/null; then
  out=$(banner 40 120)
  check "boot screen: no marker is printed" "" "$(grep -o '\$[1-9]' <<<"$out" | head -n 1)"
  # Centred by the logo's own width: (120 - 76) / 2 + 1.
  left=$(((120 - wordmark_cols) / 2 + 1))
  check "boot screen: the wordmark, centred without the markers, accent then text colour" \
    "${esc}[14;${left}H${esc}[33m████${esc}[39m" "$(grep -o "${esc}\[14;[0-9]*H${esc}\[33m█*${esc}\[39m" <<<"$out")"
  out=$(banner 40 $((wordmark_cols + 1)))
  left=$(((wordmark_cols + 1 - mark_cols) / 2 + 1))
  check "boot screen: the mark on a screen too narrow for the wordmark" \
    "${esc}[11;${left}H${esc}[33m████████${esc}[39m" "$(grep -o "${esc}\[11;[0-9]*H${esc}\[33m█*${esc}\[39m" <<<"$out")"
  out=$(banner 40 $((wordmark_cols + 2)))
  check "boot screen: the wordmark with one column each side" \
    "${esc}[14;2H${esc}[33m████${esc}[39m" "$(grep -o "${esc}\[14;[0-9]*H${esc}\[33m█*${esc}\[39m" <<<"$out")"
else
  echo "skip boot screen: no script(1)"
fi

# --- the installer's header ----------------------------------------------------
header() {
  (
    KARCHY_SRC=$root KARCHY_UI=tui KARCHY_CONSOLE=1
    source "$root/install/ui.sh"
    ui_init
    eval "ui_size() { UI_ROWS=$1 UI_COLS=$2; }"
    ui_header "Install karchy"
  )
}
out=$(TERM=xterm header 40 100)
check "installer: no marker is printed" "" "$(grep -o '\$[1-9]' <<<"$out" | head -n 1)"
check "installer: the wordmark, accent then text colour" \
  "  ${esc}[33m████${esc}[39m" "$(grep -o "^  ${esc}\[33m█*${esc}\[39m" <<<"$out" | head -n 1)"
check "installer: the wordmark's own lines" "$wordmark_first" "$(plain <<<"$out" | sed -n '2{s/^  //;p}')"
check "installer: the wordmark with one column each side" "$wordmark_first" \
  "$(TERM=xterm header 40 $((wordmark_cols + 2)) | plain | sed -n '2{s/^  //;p}')"
check "installer: the mark on a narrower screen" "$mark_first" \
  "$(TERM=xterm header 40 $((wordmark_cols + 1)) | plain | sed -n '2{s/^  //;p}')"
check "installer: the name alone where no logo fits" "  karchy  Install karchy" \
  "$(TERM=xterm header 12 100 | plain | sed -n 2p)"

# --- fastfetch -----------------------------------------------------------------
# The config names a colour for each marker of the mark's file.
config=$(sed 's|^ *//.*||' "$root/default/fastfetch/config.jsonc")
check "fastfetch: the stem is yellow, the arms the terminal's text colour" \
  '{"1":"yellow","2":"default"}' "$(jq -c '.logo.color' <<<"$config")"
check "fastfetch: it reads the mark's file" "/usr/lib/karchy/logo-mark.txt" "$(jq -r '.logo.source' <<<"$config")"
if command -v fastfetch >/dev/null; then
  out=$(fastfetch -c none --logo-type file --logo "$root/logo-mark.txt" --logo-color-1 yellow \
    --logo-color-2 default --structure break --pipe false 2>/dev/null)
  check "fastfetch: the markers become the two colours" "${esc}[33m████████${esc}[39m" \
    "$(grep -o "${esc}\[33m█*${esc}\[39m" <<<"$out" | head -n 1)"
  check "fastfetch: no marker is printed" "" "$(grep -o '\$[1-9]' <<<"$out" | head -n 1)"
else
  echo "skip fastfetch's own output: not installed"
fi

# --- the About window ----------------------------------------------------------
# karchy-launch-about gives fastfetch the theme's accent and foreground.
cat >"$work/bin/setsid" <<'STUB'
#!/bin/bash
printf '%s\n' "${@: -1}"
STUB
chmod +x "$work/bin/setsid"
check "About window: the theme's accent for the stem, its foreground for the arms" \
  " --color-keys '38;2;137;180;250' --color-title '38;2;137;180;250' --logo-color-1 '38;2;137;180;250' --logo-color-2 '38;2;205;214;244'" \
  "$(HOME=$work/home XDG_CONFIG_HOME=$work/home/.config PATH=$work/bin:$PATH bash "$root/bin/karchy-launch-about")"
mkdir -p "$work/home/.config/fastfetch"
: >"$work/home/.config/fastfetch/config.jsonc"
check "About window: a config of the user's own keeps its colours" "" \
  "$(HOME=$work/home XDG_CONFIG_HOME=$work/home/.config PATH=$work/bin:$PATH bash "$root/bin/karchy-launch-about")"

((fails == 0)) && echo "logo-colors: ok"
exit $fails
