#!/bin/bash
# A language as a package of its own (D-343), with the test-only French of
# tests/languages/: karchy-lang builds nothing without a language folder and
# karchy-lang-fr with one, and one package for each of karchy's own languages
# (with makepkg: their files and dependencies); karchy's own package leaves the folder to it;
# installed into a made-up root, `karchy-language` lists it and switches to
# it, suggests languages from a made-up computer's time zone, regional format
# and keyboard layouts (D-346), karchy-i18n, the session's LANG and (with Quickshell) the shell and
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

# The tree karchy is packaged from, its languages replaced by the test
# language, added as a translator would add one: its folder and its
# locales.json entry. The test's French is small and fixed, so what it
# checks doesn't move as the real French is translated.
tree=$t/tree
mkdir -p "$tree"
git -C "$root" ls-files -z -co --exclude-standard | grep -zv '^themes/' |
  tar -C "$root" --null -T - -cf - 2>/dev/null | tar -C "$tree" -xf -
find "$tree/default/i18n" -mindepth 1 -maxdepth 1 -type d ! -name en -exec rm -rf {} +
cp -R "$root/tests/languages/fr" "$tree/default/i18n/fr"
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
cp -R "$root/default/i18n/en" "$root/default/i18n/locales.json" "$root/default/i18n/plural.jq" "$t/english/default/i18n/"
cp "$root/LICENSE" "$t/english/"
build_dir "$t/build-en" "$t/english"
is "karchy-lang makes nothing while English is the only language" "$(names "$t/build-en")" ""
build_dir "$t/build" "$tree"
is "...and karchy-lang-fr from default/i18n/fr" "$(names "$t/build")" "karchy-lang-fr"
# karchy's own languages, as packaging/build makes them from this repository.
mkdir -p "$t/shipped"
cp -R "$root/default" "$root/LICENSE" "$t/shipped/"
build_dir "$t/build-shipped" "$t/shipped"
# The folders under default/i18n besides English: none while karchy ships
# English alone (D-349), and then no package.
shipped_codes=$(find "$root/default/i18n" -mindepth 1 -maxdepth 1 -type d ! -name en -printf '%f\n' | sort)
is "...one package for each language folder default/i18n has" "$(names "$t/build-shipped")" \
  "$(for code in $shipped_codes; do printf 'karchy-lang-%s ' "${code,,}"; done | sed 's/ $//')"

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
if [[ -n $pkg && -n $shipped_codes ]]; then
  if (cd "$t/build-shipped" && PKGDEST=$t/build-shipped SRCDEST=$t/build-shipped BUILDDIR=$t/build-shipped/work \
    makepkg --config "$t/makepkg.conf" --nodeps --noconfirm >"$t/makepkg-shipped.log" 2>&1); then
    for code in $shipped_codes; do
      lang_pkg=$(echo "$t"/build-shipped/karchy-lang-"${code,,}"-*.pkg.tar.zst)
      [[ -f $lang_pkg ]] || { bad "makepkg made no karchy-lang-${code,,}"; continue; }
      is "karchy-lang-${code,,}: the three catalogs and the license, not the maintainers' translated-from.json" \
        "$(tar -tf "$lang_pkg" | grep -v '^\.' | grep -v '/$' | sort | tr '\n' ' ')" \
        "usr/share/karchy/default/i18n/$code/cli.json usr/share/karchy/default/i18n/$code/menu.json usr/share/karchy/default/i18n/$code/shell.json usr/share/licenses/karchy-lang-${code,,}/LICENSE "
      want=$(jq -r --arg c "$code" '["karchy"] + (.[$c].packages // []) | join(" ")' "$root/default/i18n/locales.json")
      is "...depending on $want" "$(tar -xOf "$lang_pkg" .PKGINFO | sed -n 's/^depend = //p' | paste -sd' ')" "$want"
    done
  else
    bad "makepkg of karchy's languages: $(tail -5 "$t/makepkg-shipped.log")"
  fi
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
for cmd in karchy-notification-send karchy-restart-shell karchy-settings-datetime karchy-shell karchy-system-installing pkexec; do
  printf '#!/bin/bash\necho "%s $*" >>"%s/log"\n' "$cmd" "$t" >"$t/stubs/$cmd"
  chmod +x "$t/stubs/$cmd"
done
run() { env -u KARCHY_LANGUAGE_FILE -u KARCHY_LOCALES_JSON -u HYPRLAND_INSTANCE_SIGNATURE HOME="$home" XDG_CONFIG_HOME="$home/.config" \
  KARCHY_PATH="$K" PATH="$t/stubs:$K/bin:$PATH" "$@"; }
session_lang() { env -i KARCHY_PATH="$K" sh -c '. "$1"; echo "$LANG"' _ "$home/.config/uwsm/env.d/50-karchy-language"; }

is "English alone: list" "$(run karchy-language list)" $'English\ten\tEnglish'
out=$(run karchy-language fr 2>&1)
is "English alone: French can't be picked" "$?" "1"
has "...and it says how to add it" "$out" "French isn't installed: add it first with 'karchy language add fr'."

install_language
is "installed: list" "$(run karchy-language list)" $'English\ten\tEnglish\nFrançais\tfr\tFrench'
: >"$t/log"
run karchy-language fr >/dev/null 2>&1
is "karchy-language fr switches" "$(run karchy-language)" "fr"
is "...saved for the person" "$(cat "$home/.config/karchy/language")" "fr"
if grep -qix 'fr_FR.utf8' < <(locale -a 2>/dev/null); then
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
  has "...and marked as the one in use" "$text" "In use"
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
out=$(run karchy-language fr 2>&1)
has "...and French can't be picked" "$out" "isn't installed"
if command -v quickshell >/dev/null && [[ -z ${CI:-} ]]; then
  render en
  text=$(cat "$t/shots/en.txt" 2>/dev/null)
  lacks "Settings › Language & region reads English again" "$text" "Langue d'affichage"
  has "...with English as the one language" "$text" "Display language"
  has "...and the date has English month names" "$text" "$month_en"
  is "...no QML warning" "$(qml_errors "$t/render-en.log")" ""
  # The pictures, for a person to look at.
  mkdir -p "$root/out/languages" && cp "$t/shots/fr.png" "$t/shots/fr-datetime.png" "$t/shots/en.png" "$root/out/languages/" 2>/dev/null
fi

# --- Added and removed from a terminal (D-345) --------------------------------
# pacman and sudo are stand-ins: the package lists are a file, installing
# puts the package's folder into the made-up root, removing takes it out, and
# sudo's password prompt is cancelled while $t/sudo-cancel is there.
install_language
mkdir -p "$t/langpkg" && mv "$K/default/i18n/fr" "$t/langpkg/fr"
cat >"$t/stubs/pacman" <<STUB
#!/bin/bash
echo "pacman \$*" >>"$t/log"
case " \$* " in
  *" -Slq "*) cat "$t/syncdb" 2>/dev/null ;;
  *" -S "*) [[ " \$* " == *" karchy-lang-fr "* ]] && cp -R "$t/langpkg/fr" "$K/default/i18n/fr" ;;
  *" -Rns "*) [[ " \$* " == *" karchy-lang-fr "* ]] && rm -rf "$K/default/i18n/fr" ;;
esac
STUB
cat >"$t/stubs/sudo" <<STUB
#!/bin/bash
if [[ \$1 == -v ]]; then [[ ! -e "$t/sudo-cancel" ]]; exit; fi
exec "\$@"
STUB
chmod +x "$t/stubs/pacman" "$t/stubs/sudo"
run karchy-language en >/dev/null 2>&1

: >"$t/syncdb"
is "available: nothing while the repositories have no language" "$(run karchy-language available)" ""
printf 'karchy\nkarchy-lang-fr\nkarchy-lang-xx\n' >"$t/syncdb"
is "...and the languages they have that locales.json describes" "$(run karchy-language available)" $'Français\tfr\tFrench'

touch "$t/sudo-cancel"
run karchy-language add fr >/dev/null 2>&1
is "add: a cancelled password prompt exits 130" "$?" "130"
is "...and nothing is installed" "$(run karchy-language list)" $'English\ten\tEnglish'
rm -f "$t/sudo-cancel"

: >"$t/log"
out=$(run karchy-language add fr 2>&1)
is "add without switching" "$?" "0"
has "...installs the language's package" "$(cat "$t/log")" "pacman --color auto -S --needed --noconfirm -- karchy-lang-fr"
is "...which is installed now" "$(run karchy-language list)" $'English\ten\tEnglish\nFrançais\tfr\tFrench'
is "...and no longer available" "$(run karchy-language available)" ""
is "...the display language stays" "$(run karchy-language)" "en"
has "...with where to choose it" "$out" "Choose it in Settings › Language & region, or run: karchy language fr"
has "...and a notification" "$(cat "$t/log")" "karchy-notification-send -g language Français is installed Choose it in Settings › Language & region."
if command -v quickshell >/dev/null && [[ -z ${CI:-} ]]; then
  render en-fr
  text=$(cat "$t/shots/en-fr.txt" 2>/dev/null)
  has "Settings › Language & region lists it under Installed languages" "$text" "Français"
  has "...with English as the one in use" "$text" "In use"
  has "...and the page still in English" "$text" "Display language"
  is "...no QML warning" "$(qml_errors "$t/render-en-fr.log")" ""
  mkdir -p "$root/out/languages" && cp "$t/shots/en-fr.png" "$root/out/languages/" 2>/dev/null
fi

run karchy-language remove fr >/dev/null 2>&1
is "remove another language" "$?" "0"
is "...takes its package away" "$(run karchy-language list)" $'English\ten\tEnglish'
has "...with pacman" "$(cat "$t/log")" "pacman --color auto -Rns --noconfirm -- karchy-lang-fr"

out=$(run karchy-language add fr --switch 2>&1)
is "add and switch" "$?" "0"
is "...the display language is the new one" "$(run karchy-language)" "fr"
has "...and says so" "$out" "French is your display language now."

out=$(run karchy-language remove fr 2>&1)
is "remove is refused for the language in use" "$?" "1"
has "...with what to do" "$out" "French is your display language. Switch to another language first, then remove it."
is "...and it stays" "$(run karchy-language)" "fr"

run karchy-language en >/dev/null 2>&1
touch "$t/sudo-cancel"
run karchy-language remove fr >/dev/null 2>&1
is "remove: a cancelled password prompt exits 130" "$?" "130"
is "...and the language stays installed" "$(run karchy-language list)" $'English\ten\tEnglish\nFrançais\tfr\tFrench'
rm -f "$t/sudo-cancel"
run karchy-language remove fr >/dev/null 2>&1

# --- Display language lists every language (D-346) ----------------------------
# Suggestions come from a made-up computer (KARCHY_HINT_ROOT): its time zone,
# glibc's locales, xkeyboard-config's layouts; the person's regional format
# and layouts are their own files. Made-up languages join French in the
# registry and the package lists for this part.
hints=$t/hints
mkdir -p "$hints/etc" "$hints/usr/share/zoneinfo/Europe" "$hints/usr/share/i18n/locales" "$hints/usr/share/X11/xkb/rules"
printf '# country\tcoordinates\tzone\nCH\t+4723+00832\tEurope/Zurich\nDE\t+5230+01322\tEurope/Berlin\tmost of Germany\n' >"$hints/usr/share/zoneinfo/zone.tab"
printf 'DE,DK,NO,SE,SJ\t+5230+01322\tEurope/Berlin\nFR,MC\t+4852+00220\tEurope/Paris\n' >"$hints/usr/share/zoneinfo/zone1970.tab"
touch "$hints/usr/share/zoneinfo/"{UTC,Europe/Berlin,Europe/Zurich,Europe/Paris}
glibc_locale() { printf 'LC_ADDRESS\nlang_ab      "%s"\nlang_term    "%s"\nlang_lib    "%s"\nEND LC_ADDRESS\n' "${1%%_*}" "$2" "$3" >"$hints/usr/share/i18n/locales/$1"; }
glibc_locale de_DE deu ger; glibc_locale de_CH deu ger; glibc_locale fr_CH fra fre; glibc_locale it_CH ita ita
glibc_locale fr_FR fra fre; glibc_locale fr_MC fra fre; glibc_locale es_ES spa spa; glibc_locale ja_JP jpn jpn
glibc_locale pt_PT por por; glibc_locale pt_BR por por; glibc_locale en_US eng eng
xkb_layout() { # <name> <country> <language>...
  local name=$1 country=$2 language
  shift 2
  printf '<layout>\n<configItem>\n<name>%s</name>\n<countryList>\n<iso3166Id>%s</iso3166Id>\n</countryList>\n<languageList>\n' "$name" "$country"
  for language; do printf '<iso639Id>%s</iso639Id>\n' "$language"; done
  printf '</languageList>\n</configItem>\n<variantList>\n<variant>\n<configItem>\n<name>nodeadkeys</name>\n<languageList><iso639Id>zzz</iso639Id></languageList>\n</configItem>\n</variant>\n</variantList>\n</layout>\n'
}
{ echo '<layoutList>'; xkb_layout us US eng; xkb_layout de DE deu; xkb_layout jp JP jpn; xkb_layout br BR por; xkb_layout ch CH deu gsw; echo '</layoutList>'; } \
  >"$hints/usr/share/X11/xkb/rules/evdev.xml"
computer() { # <time zone> <layouts> [<regional format>]
  ln -sfn "$hints/usr/share/zoneinfo/$1" "$hints/etc/localtime"
  mkdir -p "$home/.config/karchy"
  echo "XKBLAYOUT=$2" >"$home/.config/karchy/keyboard-layouts"
  if [[ -n ${3:-} ]]; then echo "format=$3" >"$home/.config/karchy/region.conf"; else rm -f "$home/.config/karchy/region.conf"; fi
}
codes() { cut -f2 | tr '\n' ' '; }

registry=$(cat "$K/default/i18n/locales.json")
jq '. + {
  de: {name: "Deutsch", englishName: "German", locale: "de_DE.UTF-8"},
  es: {name: "Español", englishName: "Spanish", locale: "es_ES.UTF-8"},
  ja: {name: "日本語", englishName: "Japanese", locale: "ja_JP.UTF-8"},
  pt: {name: "Português", englishName: "Portuguese", locale: "pt_PT.UTF-8"},
  "pt-BR": {name: "Português (Brasil)", englishName: "Portuguese (Brazil)", locale: "pt_BR.UTF-8"}
}' <<<"$registry" >"$K/default/i18n/locales.json"
printf 'karchy\nkarchy-lang-%s\n' de es fr ja pt pt-br >"$t/syncdb"
export KARCHY_HINT_ROOT=$hints

computer UTC us
is "suggested: nothing where nothing points at a language" "$(run karchy-language suggested)" ""
is "available: by English name" "$(run karchy-language available | codes)" "fr de ja pt pt-BR es "
computer Europe/Berlin de
is "suggested: Europe/Berlin with a German layout is German" "$(run karchy-language suggested)" $'Deutsch\tde\tGerman'
computer Europe/Berlin us
is "...and so is the time zone alone, with its one country of zone.tab" "$(run karchy-language suggested | codes)" "de "
computer Europe/Paris us
is "...a zone only zone1970.tab has" "$(run karchy-language suggested | codes)" "fr "
computer UTC us,jp
is "...the keyboard layouts alone" "$(run karchy-language suggested | codes)" "ja "
computer Europe/Zurich jp pt_BR.UTF-8
is "...the regional format first, its own territory leading, then the zone's country, then the layouts" \
  "$(run karchy-language suggested | codes)" "pt-BR pt de fr ja "
computer UTC br
is "...a layout's country picks among one language's" "$(run karchy-language suggested | codes)" "pt-BR pt "
computer Europe/Paris us
cp -R "$t/langpkg/fr" "$K/default/i18n/fr"
is "...an installed language isn't suggested" "$(run karchy-language suggested)" ""
rm -rf "$K/default/i18n/fr"

# The page: the installed languages, then Suggested, then the rest; picking
# one that isn't installed adds it in the terminal and switches to it.
if command -v quickshell >/dev/null && [[ -z ${CI:-} ]]; then
  mkdir -p "$t/pagebin"
  cat >"$t/pagebin/karchy-language" <<STUB
#!/bin/bash
exec env -u HYPRLAND_INSTANCE_SIGNATURE PATH="$t/stubs:$K/bin:\$PATH" KARCHY_PATH="$K" KARCHY_HINT_ROOT="$hints" "$K/bin/karchy-language" "\$@"
STUB
  # The floating terminal: the command is run here, and its exit status kept.
  cat >"$t/pagebin/karchy-launch-floating-terminal-with-presentation" <<STUB
#!/bin/bash
echo "terminal \$*" >>"$t/log"
"\$@" >/dev/null 2>&1
echo "terminal exit \$?" >>"$t/log"
STUB
  chmod +x "$t/pagebin/"*
  page() { # <shot>...
    ln -sfn "$root/themes" "$K/themes"
    "$root/tools/shell-render" --log --repo "$K" --home "$home" --bin "$t/pagebin" --out "$t/shots" --wait 3000 \
      --payload '{"section":"language"}' settings "$@" >"$t/render-page.log" 2>&1
  }
  # "<x>,<y>" inside the first drawn text that is exactly this, right of the labels.
  point() { awk -F '\t' -v text="$2" '$NF == text && $2 > 400 { print $2 + 20 "," $1 + 6; exit }' "$t/shots/$1.txt"; }
  row() { awk -F '\t' -v text="$2" '$NF == text && $2 > 400 { print NR; exit }' "$t/shots/$1.txt"; }
  below() { # <shot> <text>...: each drawn under the one before
    local shot=$1 last=0 line text
    shift
    for text; do
      line=$(awk -F '\t' -v text="$text" -v last="$last" '$NF == text && $2 > 400 && $1 > last { print $1; exit }' "$t/shots/$shot.txt")
      [[ -n $line ]] || return 1
      last=$line
    done
  }

  computer Europe/Berlin de
  page closed:1100x800
  trigger=$(point closed English)
  page "list:1100x800:click=$trigger wait=500"
  text=$(cat "$t/shots/list.txt" 2>/dev/null)
  if below list English SUGGESTED Deutsch German "OTHER LANGUAGES" Français French 日本語 Português "Português (Brasil)" Español; then
    ok "Display language lists the installed language, the suggested one, then the rest by English name"
  else
    bad "Display language's list: $text"
  fi
  is "...no QML warning" "$(qml_errors "$t/render-page.log")" ""
  mkdir -p "$root/out/languages" && cp "$t/shots/list.png" "$root/out/languages/" 2>/dev/null

  # Typing finds a language by either name; the headings don't match.
  page "find:1100x800:click=$trigger wait=400 text=span wait=300"
  text=$(sed 1d "$t/shots/find.txt" | awk -F '\t' '$2 > 400')
  has "typing an English name finds the language" "$text" "Español"
  lacks "...and no other" "$text" "Deutsch"
  page "find-heading:1100x800:click=$trigger wait=400 text=other wait=300"
  lacks "a heading isn't matched" "$(awk -F '\t' '$2 > 400' "$t/shots/find-heading.txt")" "Français"

  # A cancelled password: the terminal closes (130) and English stays.
  french=$(point list Français)
  touch "$t/sudo-cancel"
  : >"$t/log"
  page "cancelled:1100x800:click=$trigger wait=500 move=$french click=$french wait=1500"
  has "picking a language that isn't installed adds it in the terminal, to switch" "$(cat "$t/log")" "terminal karchy-language add fr --switch"
  has "...a cancelled password prompt exits 130" "$(cat "$t/log")" "terminal exit 130"
  is "...and the display language stays" "$(run karchy-language)" "en"
  has "...on the page too" "$(cat "$t/shots/cancelled.txt")" "Display language"
  rm -f "$t/sudo-cancel"

  : >"$t/log"
  page "picked:1100x800:click=$trigger wait=500 move=$french click=$french wait=2500" "picked-list:1100x800:click=$trigger wait=500"
  has "with the password, the package is installed" "$(cat "$t/log")" "pacman --color auto -S --needed --noconfirm -- karchy-lang-fr"
  has "...the terminal ends well" "$(cat "$t/log")" "terminal exit 0"
  is "...and the new language is the display language" "$(run karchy-language)" "fr"
  has "...which the page follows" "$(cat "$t/shots/picked.txt")" "Langue d'affichage"
  if below picked-list Français English SUGGESTED Deutsch "OTHER LANGUAGES" 日本語; then
    ok "...and lists first, as the one in use, before English"
  else
    bad "the list after the switch: $(cat "$t/shots/picked-list.txt")"
  fi
  is "...no QML warning" "$(qml_errors "$t/render-page.log")" ""
  run karchy-language en >/dev/null 2>&1
  run karchy-language remove fr >/dev/null 2>&1
fi

# The same from the command: a cancelled add that would switch changes nothing.
touch "$t/sudo-cancel"
run karchy-language add fr --switch >"$t/add.log" 2>&1
is "add --switch: a cancelled password prompt exits 130" "$?" "130"
is "...and keeps the language" "$(run karchy-language)" "en"
rm -f "$t/sudo-cancel"
unset KARCHY_HINT_ROOT
printf '%s\n' "$registry" >"$K/default/i18n/locales.json"
printf 'karchy\nkarchy-lang-fr\nkarchy-lang-xx\n' >"$t/syncdb"
rm -f "$home/.config/karchy/keyboard-layouts" "$home/.config/karchy/region.conf"

# Quick install lists the same languages, and installs and removes through
# the same command.
status=$(run karchy-quick-install status 2>/dev/null)
is "Quick install lists the language the repositories have" "$(jq -c '[.languages[] | [.id, .name, .category, .packages[0], .language]]' <<<"$status")" \
  '[["lang-fr","Français","display-languages","karchy-lang-fr","fr"]]'
is "...as not installed" "$(jq -c '.installed["lang-fr"]' <<<"$status")" "null"
: >"$t/log"
run karchy-quick-install install lang-fr >/dev/null 2>&1
is "Quick install's install adds it" "$?" "0"
has "...through pacman" "$(cat "$t/log")" "pacman --color auto -S --needed --noconfirm -- karchy-lang-fr"
is "...without switching to it" "$(run karchy-language)" "en"
status=$(run karchy-quick-install status 2>/dev/null)
is "...and shows it installed" "$(jq -c '[.installed["lang-fr"], (.languages | length)]' <<<"$status")" '["",1]'
touch "$t/sudo-cancel"
run karchy-quick-install remove lang-fr >/dev/null 2>&1
is "Quick install's remove: a cancelled password prompt exits 130" "$?" "130"
rm -f "$t/sudo-cancel"
run karchy-quick-install remove lang-fr >/dev/null 2>&1
is "Quick install's remove takes it away" "$(run karchy-language list)" $'English\ten\tEnglish'
run karchy-quick-install install lang-xx >/dev/null 2>&1
is "a language the repositories don't have isn't an entry" "$?" "1"

out=$(run karchy-language remove en 2>&1)
is "English can't be removed" "$?" "1"
has "...as part of karchy" "$out" "English is part of karchy and can't be removed."
printf 'karchy\n' >"$t/syncdb"
out=$(run karchy-language add fr 2>&1)
is "a language the repositories don't have can't be added" "$?" "1"
has "...and says why" "$out" "French can't be added: the package repositories have no karchy-lang-fr package."
out=$(run karchy-language add xx 2>&1)
has "an unknown code is refused" "$out" "Unknown language code: xx"

# Each language karchy ships has its entry in the registry and its three
# catalogs; the test language never reaches them.
has "the shipped locales.json describes English" "$(jq -r 'keys | join(" ")' "$root/default/i18n/locales.json")" "en"
for code in $shipped_codes; do
  jq -e --arg c "$code" 'has($c)' "$root/default/i18n/locales.json" >/dev/null || bad "locales.json has no entry for $code"
  [[ -f $root/default/i18n/$code/shell.json && -f $root/default/i18n/$code/cli.json && -f $root/default/i18n/$code/menu.json ]] ||
    bad "default/i18n/$code/ lacks a catalog"
done
cmp -s "$root/default/i18n/fr/shell.json" "$root/tests/languages/fr/shell.json" &&
  bad "default/i18n/fr is the test's French"
ok "...each with its folder of three catalogs"

echo "languages: $pass passed, $failed failed"
((failed == 0))
