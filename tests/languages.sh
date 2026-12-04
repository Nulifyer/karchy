#!/bin/bash
# A language as a package of its own (D-343), with the test-only French of
# tests/languages/: karchy-lang builds nothing without a language folder and
# karchy-lang-fr with one; karchy's own package leaves the folder to it;
# installed into a made-up root, `karchy-language` lists it and switches to
# it, karchy-i18n, the session's LANG and (with Quickshell) the shell and
# Settings › Language & region follow; removed, everyone who had it is in English
# again, without errors. makepkg builds the real package where it is
# installed; without it, the PKGBUILDs' package() functions are run as
# makepkg runs them (NO_MAKEPKG=1 tries that here).

set -uo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
t=$(mktemp -d)
trap 'chmod -R u+w "$t" 2>/dev/null; [[ -n ${KEEP:-} ]] || rm -rf "$t"' EXIT
pass=0 failed=0
ok() { echo "ok   $1"; pass=$((pass + 1)); }
bad() { echo "FAIL $1"; failed=$((failed + 1)); }
is() { if [[ $2 == "$3" ]]; then ok "$1"; else bad "$1: got [$2] want [$3]"; fi; }
has() { if grep -qF -- "$3" <<<"$2"; then ok "$1"; else bad "$1: no [$3] in [${2:0:400}]"; fi; }
lacks() { if grep -qF -- "$3" <<<"$2"; then bad "$1: [$3] is there"; else ok "$1"; fi; }
# A QML warning or error names its file and line ("Foo.qml:12: TypeError").
qml_errors() { grep -E '\.qml:[0-9]+|TypeError|ReferenceError|SyntaxError' "$1"; }

# The tree karchy is packaged from, with the test language added as a
# translator would add one: its folder and its locales.json entry.
tree=$t/tree
mkdir -p "$tree"
git -C "$root" ls-files -z -co --exclude-standard | grep -zv '^themes/' |
  tar -C "$root" --null -T - -cf - 2>/dev/null | tar -C "$tree" -xf -
plain_registry=$(cat "$tree/default/i18n/locales.json")
cp -r "$root/tests/languages/fr" "$tree/default/i18n/fr"
jq -s '.[0] * .[1]' "$root/default/i18n/locales.json" "$root/tests/languages/locales.json" >"$tree/default/i18n/locales.json"

out=$("$tree/tools/i18n-check" --root "$tree" 2>&1) && ok "the language's catalogs pass tools/i18n-check" || bad "i18n-check: $out"

# --- The build ---------------------------------------------------------------
# A build folder as packaging/build makes one: the PKGBUILD, locales.json
# beside it (karchy:beside), karchy-src.tar.gz of the tree.
build_dir() { # <dir> <tree>
  mkdir -p "$1"
  cp "$root/packaging/pkgbuilds/karchy-lang/PKGBUILD" "$1/"
  cp "$2/default/i18n/locales.json" "$1/"
  tar -C "$2/.." -czf "$1/karchy-src.tar.gz" --transform "s|^${2##*/}|karchy|" "${2##*/}/default/i18n" "${2##*/}/LICENSE"
}
names() { python3 -I -c '
import importlib.machinery, importlib.util, os, sys
from pathlib import Path
loader = importlib.machinery.SourceFileLoader("build", sys.argv[1])
spec = importlib.util.spec_from_loader("build", loader)
build = importlib.util.module_from_spec(spec)
loader.exec_module(build)
print(" ".join(build.split_names(Path(sys.argv[2]), dict(os.environ))))' "$root/packaging/build" "$1"; }

mkdir -p "$t/english/default/i18n"
cp -r "$root/default/i18n/." "$t/english/default/i18n/"
cp "$root/LICENSE" "$t/english/"
build_dir "$t/build-en" "$t/english"
is "karchy-lang makes nothing while English is the only language" "$(names "$t/build-en")" ""
build_dir "$t/build" "$tree"
is "...and karchy-lang-fr from default/i18n/fr" "$(names "$t/build")" "karchy-lang-fr"

pkg=""
if [[ -z ${NO_MAKEPKG:-} ]] && command -v makepkg >/dev/null && command -v fakeroot >/dev/null && (( EUID != 0 )); then
  printf 'source /etc/makepkg.conf\nOPTIONS=(!strip docs !libtool !staticlibs emptydirs zipman purge !debug !lto !autodeps)\nPKGEXT=.pkg.tar.zst\n' >"$t/makepkg.conf"
  if (cd "$t/build" && PKGDEST=$t/build SRCDEST=$t/build BUILDDIR=$t/build/work \
    makepkg --config "$t/makepkg.conf" --nodeps --noconfirm >"$t/makepkg.log" 2>&1); then
    pkg=$(echo "$t"/build/karchy-lang-fr-*.pkg.tar.zst)
    ok "makepkg builds it"
    is "...its files: the three catalogs and the license" "$(tar -tf "$pkg" | grep -v '^\.' | grep -v '/$' | sort | tr '\n' ' ')" \
      "usr/share/karchy/default/i18n/fr/cli.json usr/share/karchy/default/i18n/fr/menu.json usr/share/karchy/default/i18n/fr/shell.json usr/share/licenses/karchy-lang-fr/LICENSE "
    info=$(tar -xOf "$pkg" .PKGINFO)
    has "...depending on karchy" "$info" "depend = karchy"
    has "...named for its language" "$info" "pkgdesc = karchy in French"
  else
    bad "makepkg: $(tail -5 "$t/makepkg.log")"
  fi
else
  echo "skip makepkg is not here: the package() functions stand in"
fi

# --- Installed into a made-up root ------------------------------------------
fakeroot_dir=$t/root
mkdir -p "$t/src-karchy" "$fakeroot_dir"
ln -s "$tree" "$t/src-karchy/karchy"
if ! srcdir=$t/src-karchy pkgdir=$fakeroot_dir pkgname=karchy pkgver=0 HOME=$t/home \
  bash -c 'set -e; umask 022; cd "$srcdir"; source "$1"; package' _ "$root/packaging/pkgbuilds/karchy/PKGBUILD" \
  >"$t/karchy-package.log" 2>&1 </dev/null; then
  bad "karchy's package(): $(tail -3 "$t/karchy-package.log")"
fi
K=$fakeroot_dir/usr/share/karchy
is "karchy's package leaves the language folder to its own" "$(ls "$K/default/i18n" | tr '\n' ' ')" "en locales.json plural.jq "

install_language() {
  if [[ -n $pkg ]]; then
    tar -C "$fakeroot_dir" -xf "$pkg" --exclude='.*'
  else
    mkdir -p "$t/src-lang"
    ln -sfn "$tree" "$t/src-lang/karchy"
    srcdir=$t/src-lang pkgdir=$fakeroot_dir bash -c 'set -e; cd "$1"; source ./PKGBUILD; _package_language fr' _ "$t/build" \
      >/dev/null 2>&1 || bad "karchy-lang-fr's package()"
  fi
}
remove_language() { rm -rf "$K/default/i18n/fr"; }

# The person's session: stand-ins for root, the shell and the notifications.
home=$t/home
mkdir -p "$home/.config" "$t/stubs"
for cmd in karchy-notification-send karchy-restart-shell karchy-settings-datetime pkexec; do
  printf '#!/bin/bash\necho "%s $*" >>"%s/log"\n' "$cmd" "$t" >"$t/stubs/$cmd"
  chmod +x "$t/stubs/$cmd"
done
run() { env -u KARCHY_LANGUAGE_FILE -u KARCHY_LOCALES_JSON -u HYPRLAND_INSTANCE_SIGNATURE HOME="$home" XDG_CONFIG_HOME="$home/.config" \
  KARCHY_PATH="$K" PATH="$t/stubs:$K/bin:$PATH" "$@"; }
session_lang() { env -i KARCHY_PATH="$K" sh -c '. "$1"; echo "$LANG"' _ "$home/.config/uwsm/env.d/50-karchy-language"; }

is "English alone: list" "$(run karchy-language list)" $'English\ten\tEnglish'
out=$(run karchy-language fr 2>&1)
is "English alone: French can't be picked" "$?" "1"
has "...and it says which package" "$out" "French isn't installed: install the karchy-lang-fr package first."

install_language
is "installed: list" "$(run karchy-language list)" $'English\ten\tEnglish\nFrançais\tfr\tFrench'
: >"$t/log"
run karchy-language fr >/dev/null 2>&1
is "karchy-language fr switches" "$(run karchy-language)" "fr"
is "...saved for the person" "$(cat "$home/.config/karchy/language")" "fr"
if locale -a 2>/dev/null | grep -qix 'fr_FR.utf8'; then
  ok "...fr_FR.UTF-8 is compiled here already"
else
  has "...compiling fr_FR.UTF-8 through the root helper" "$(cat "$t/log")" "pkexec /usr/lib/karchy/locale-generate fr_FR.UTF-8 fr_FR.UTF-8"
fi
has "...in French" "$(cat "$t/log")" "karchy-notification-send -g language La langue est maintenant Français"
has "...and the month names follow (D-339)" "$(cat "$t/log")" "karchy-settings-datetime apply"
is "the session's LANG" "$(session_lang)" "fr_FR.UTF-8"
is "karchy-i18n reads French" "$(run karchy-i18n update.later)" "Plus tard"
is "...and English where French has nothing" "$(run karchy-i18n update.restartNow)" "Restart now"
is "karchy-language locale" "$(run karchy-language locale)" "fr_FR.UTF-8"
is "karchy-language names" "$(run karchy-language names)" "french"
has "Settings' search finds the language row" "$(run karchy-settings-search --hardware)" '"languages":true'

# The shell, drawn offscreen with the installed tree (tools/shell-render).
render() { # <name> [<page>]
  ln -sfn "$root/themes" "$K/themes"
  "$root/tools/shell-render" --log --repo "$K" --home "$home" --out "$t/shots" --wait 3000 \
    --payload "{\"section\":\"${2:-language}\"}" settings "$1:1100x800" >"$t/render-$1.log" 2>&1
}
month_fr=$(LC_ALL=C date +%m | awk '{split("janvier février mars avril mai juin juillet août septembre octobre novembre décembre", m, " "); print m[$1 + 0]}')
month_en=$(LC_ALL=C date +%B)
if command -v quickshell >/dev/null && [[ -z ${CI:-} ]]; then
  render fr
  text=$(cat "$t/shots/fr.txt" 2>/dev/null)
  has "Settings › Language & region shows the language row, in French" "$text" "Langue d'affichage"
  has "...with French picked" "$text" "Français"
  has "...and the date with French month names" "$text" "$month_fr"
  is "...no QML warning" "$(qml_errors "$t/render-fr.log")" ""
  # The language is that page's alone (D-345).
  render fr-datetime datetime
  text=$(cat "$t/shots/fr-datetime.txt" 2>/dev/null)
  has "Settings › Date & time is drawn" "$text" "Time zone"
  lacks "...without the language row" "$text" "Langue d'affichage"
  is "...no QML warning" "$(qml_errors "$t/render-fr-datetime.log")" ""
else
  echo "skip Quickshell is not here: the shell isn't drawn"
fi

# --- Removed ------------------------------------------------------------------
remove_language
is "removed: list" "$(run karchy-language list)" $'English\ten\tEnglish'
is "...the person whose language it was reads English" "$(run karchy-language)" "en"
is "...though their choice stays saved" "$(cat "$home/.config/karchy/language")" "fr"
is "...karchy-i18n in English" "$(run karchy-i18n update.later)" "Later"
is "...the session's LANG at the next sign-in" "$(session_lang)" "en_US.UTF-8"
is "...the locale" "$(run karchy-language locale)" "en_US.UTF-8"
is "...the month-name word" "$(run karchy-language names)" "english"
has "...Settings' search has no language row" "$(run karchy-settings-search --hardware)" '"languages":false'
out=$(run karchy-language fr 2>&1)
has "...and French can't be picked" "$out" "isn't installed"
if command -v quickshell >/dev/null && [[ -z ${CI:-} ]]; then
  render en
  text=$(cat "$t/shots/en.txt" 2>/dev/null)
  lacks "Settings › Language & region has no language row" "$text" "Langue d'affichage"
  lacks "...nor an English one" "$text" "Display language"
  has "...and the date has English month names" "$text" "$month_en"
  is "...no QML warning" "$(qml_errors "$t/render-en.log")" ""
  # The pictures, for a person to look at.
  mkdir -p "$root/out/languages" && cp "$t/shots/fr.png" "$t/shots/fr-datetime.png" "$t/shots/en.png" "$root/out/languages/" 2>/dev/null
fi

# English's registry is karchy's own; the test language never reaches it.
is "the shipped locales.json is English's alone" "$plain_registry" "$(cat "$root/default/i18n/locales.json")"
is "...and lists English" "$(jq -r 'keys | join(" ")' "$root/default/i18n/locales.json")" "en"

echo "languages: $pass passed, $failed failed"
((failed == 0))
