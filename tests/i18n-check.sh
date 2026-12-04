#!/bin/bash
# tools/i18n-check (D-342): interface text can't bypass the catalogs. Each
# rule on a made-up tree (fails on the case, passes once it is right), then
# the repository itself.

set -uo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
check=$root/tools/i18n-check
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
pass=0 failed=0
ok() { echo "ok   $1"; pass=$((pass + 1)); }
bad() { echo "FAIL $1"; failed=$((failed + 1)); }
# fails <name> <pattern>: the check fails and says <pattern>.
fails() {
  local out
  if out=$("$check" --root "$t/r" 2>&1); then bad "$1: passed"; echo "$out" | sed 's/^/     /'
  elif grep -qF -- "$2" <<<"$out"; then ok "$1"
  else bad "$1: no \"$2\""; echo "$out" | sed 's/^/     /'; fi
}
passes() {
  local out
  if out=$("$check" --root "$t/r" 2>&1); then ok "$1"; else bad "$1"; echo "$out" | sed 's/^/     /'; fi
}

# A tree that passes: one key of each kind, read once each.
fresh() {
  rm -rf "$t/r"
  mkdir -p "$t/r"/{bin,shell/plugins/demo,default/i18n/en,default/karchy,tools}
  printf '{"en": {"name": "English", "locale": "en_US.UTF-8"}}\n' >"$t/r/default/i18n/locales.json"
  printf '{"demo.title": "Demo", "demo.items": {"one": "%%1 item", "other": "%%1 items"}}\n' >"$t/r/default/i18n/en/shell.json"
  printf '{"demo.done": "Done: %%1"}\n' >"$t/r/default/i18n/en/cli.json"
  printf '{"root": {"label": "Search"}, "demo": {"label": "Demo", "description": "A demo row"}}\n' >"$t/r/default/i18n/en/menu.json"
  printf '{\n  // a comment\n  "demo": {"label": "Demo", "description": "A demo row",},\n}\n' >"$t/r/default/karchy/karchy-menu.jsonc"
  cat >"$t/r/shell/plugins/demo/Page.qml" <<'EOF'
import QtQuick
Item {
  property string title: I18n.t("demo.title")
  Text { text: I18n.tn("demo.items", 2).arg(2) }
  Text { text: root.icon; textFormat: Text.PlainText }
  Text { text: "ddd d MMM" }
  Text { text: "network.ready" }
}
EOF
  cat >"$t/r/bin/karchy-demo" <<'EOF'
#!/bin/bash
karchy-notification-send -g printer "$(karchy-i18n demo.done "$1")"
EOF
}

fresh
passes "a tree whose text all goes through the catalogs"

fresh
printf '  Text { text: "Hello there" }\n}\n' >>"$t/r/shell/plugins/demo/Page.qml"
sed -i '0,/^}$/{/^}$/d}' "$t/r/shell/plugins/demo/Page.qml"
fails "a QML text written in English" 'literal (qml): "Hello there"'

fresh
sed -i 's|I18n.t("demo.title")|"Apps"|' "$t/r/shell/plugins/demo/Page.qml"
fails "a word made only of date-pattern letters" 'literal (qml): "Apps"'

fresh
sed -i 's|I18n.t("demo.title")|"e.g. 128G"|' "$t/r/shell/plugins/demo/Page.qml"
fails "an example with no three-letter word" 'literal (qml): "e.g. 128G"'

fresh
sed -i 's|I18n.t("demo.title")|root.busy ? "Working…" : I18n.t("demo.title")|' "$t/r/shell/plugins/demo/Page.qml"
fails "...either arm of a ternary" '"Working…"'

fresh
sed -i 's|I18n.t("demo.title")|"Used " + I18n.t("demo.title")|' "$t/r/shell/plugins/demo/Page.qml"
fails "...glued to a translated one" '"Used "'

fresh
sed -i 's|^  property string title: .*|&\n  property string message: "Hello there" // i18n: ignore (an IPC value)|' "$t/r/shell/plugins/demo/Page.qml"
passes "an \"i18n: ignore\" comment lets its line through"

fresh
sed -i 's|I18n.t("demo.title")|"Hyprland"|' "$t/r/shell/plugins/demo/Page.qml"
fails "a brand name not in the allow file" '"Hyprland"'
printf '# brands\nHyprland\n' >"$t/r/tools/i18n-check.allow"
sed -i 's|^  property string title: "Hyprland"|  property string title: "Hyprland"\n  property string heading: I18n.t("demo.title")|' "$t/r/shell/plugins/demo/Page.qml"
passes "...and listed in it"

fresh
printf 'karchy-notification-send -g printer "Saved $1" "Open it from $(karchy-i18n demo.done x)"\n' >>"$t/r/bin/karchy-demo"
fails "a notification in English" 'literal (notify): "Saved "'

fresh
printf 'karchy-notification-send -g printer "$name installed"\n' >>"$t/r/bin/karchy-demo"
fails "a word beside a value" 'literal (notify): " installed"'

fresh
printf 'choice=$(karchy-gum choose --header "Which one?" "$a" "$b")\n' >>"$t/r/bin/karchy-demo"
fails "a prompt inside \$(...)" 'literal (prompt): "Which one?"'

fresh
printf 'karchy-gum confirm \\\n  "Really?" || exit 130\n' >>"$t/r/bin/karchy-demo"
fails "a prompt continued over lines" '"Really?"'

fresh
printf 'karchy-file-choose --title "$(karchy-i18n demo.done x)" --filter "$(karchy-i18n demo.done x)|*.iso *.img"\n' >>"$t/r/bin/karchy-demo"
passes "a file pattern after a translated name"

# The baseline: what is listed may stay, as often as listed, and no more;
# it only shrinks.
fresh
printf '  Text { text: "Old words" }\n  Text { text: "Old words" }\n}\n' >>"$t/r/shell/plugins/demo/Page.qml"
sed -i '0,/^}$/{/^}$/d}' "$t/r/shell/plugins/demo/Page.qml"
"$check" --root "$t/r" --baseline >/dev/null
passes "English that was there before is baselined"
printf '  Text { text: "Old words" }\n}\n' >>"$t/r/shell/plugins/demo/Page.qml"
sed -i '0,/^}$/{/^}$/d}' "$t/r/shell/plugins/demo/Page.qml"
fails "...but a third copy isn't" '"Old words"'
sed -i '0,/"Old words"/{/"Old words"/d}' "$t/r/shell/plugins/demo/Page.qml"
sed -i '0,/"Old words"/{/"Old words"/d}' "$t/r/shell/plugins/demo/Page.qml"
fails "one moved to the catalog: the baseline must shrink" "shrink it with tools/i18n-check --baseline"
"$check" --root "$t/r" --baseline >/dev/null
passes "...and passes once it has"
[[ $(grep -c '^1	' "$t/r/tools/i18n-check.baseline") == 1 ]] && ok "...to one" || bad "...to one: $(cat "$t/r/tools/i18n-check.baseline")"

# Keys.
fresh
sed -i 's|I18n.t("demo.title")|I18n.t("demo.missing")|' "$t/r/shell/plugins/demo/Page.qml"
fails "a key en/shell.json lacks" "key: demo.missing isn't in en/shell.json"
fails "...and the one no longer read" "en/shell.json: key: demo.title is read nowhere"

fresh
sed -i 's|I18n.t("demo.title")|I18n.t("demo." + kind)|' "$t/r/shell/plugins/demo/Page.qml"
passes "a key completed at run time reads every key it starts"

fresh
printf 'karchy-i18n --count "$(wc -l <<<"$x")" demo.gone\n' >>"$t/r/bin/karchy-demo"
fails "a command's key en/cli.json lacks, after a --count" "key: demo.gone isn't in en/cli.json"

fresh
sed -i 's|karchy-i18n demo.done "$1"|karchy-i18n "demo.${what}"|' "$t/r/bin/karchy-demo"
passes "a command's key completed at run time"

fresh
printf 'say() { karchy-i18n "$@"; echo; }\nsay demo.done\n' >>"$t/r/bin/karchy-demo"
sed -i 's|"$(karchy-i18n demo.done "$1")"|"$1"|' "$t/r/bin/karchy-demo"
passes "a script's own short name for karchy-i18n"

# The menu catalog.
fresh
sed -i 's|"label": "Demo", "description": "A demo row",|"label": "Demo row", "description": "A demo row",|' "$t/r/default/karchy/karchy-menu.jsonc"
fails "en/menu.json names a row as the menu doesn't" 'en/menu.json: demo is'

# Catalogs and language folders.
fresh
printf '{"demo.title": "Demo", "demo.items": {"one": "%%1 item", "lots": "%%1 items"}}\n' >"$t/r/default/i18n/en/shell.json"
fails "a plural entry without \"other\"" 'demo.items has no "other" form'

fresh
mkdir -p "$t/r/default/i18n/xx"
printf '{"demo.title": "Xemo"}\n' >"$t/r/default/i18n/xx/shell.json"
fails "a language locales.json doesn't list" "locales.json has no entry for xx"
fails "...missing a catalog" "xx/cli.json is missing"
printf '{"en": {"name": "English"}, "xx": {"name": "Xx"}}\n' >"$t/r/default/i18n/locales.json"
printf '{"demo.done": "Fertig"}\n' >"$t/r/default/i18n/xx/cli.json"
printf '{"demo": {"label": "Xemo"}}\n' >"$t/r/default/i18n/xx/menu.json"
fails "a translation that drops a placeholder" "xx/cli.json: demo.done has [], English has ['1']"
printf '{"demo.done": "Fertig: %%1", "demo.nope": "x"}\n' >"$t/r/default/i18n/xx/cli.json"
fails "a translation with a key English lacks" "demo.nope isn't in English's catalog"
printf '{"demo.done": "Fertig: %%1"}\n' >"$t/r/default/i18n/xx/cli.json"
printf '{"demo.items": {"one": "%%1 Ding", "few": "%%2 Dinge", "other": "%%1 Dinge"}}\n' >"$t/r/default/i18n/xx/shell.json"
fails "a plural form with a placeholder its other lacks" "demo.items.few has a %N"
printf '{"demo.items": {"one": "ein Ding", "other": "%%1 Dinge"}}\n' >"$t/r/default/i18n/xx/shell.json"
passes "a complete language, a form saying the number in words"

# karchy-i18n outside a session (a test, CI): the catalogs of its own tree.
is_out=$(env -u KARCHY_PATH "$root/bin/karchy-i18n" update.later)
[[ $is_out == Later ]] && ok "karchy-i18n without KARCHY_PATH reads its own tree" || bad "karchy-i18n without KARCHY_PATH: $is_out"

# The repository.
if out=$("$check" 2>&1); then ok "the repository: $out"; else bad "the repository"; echo "$out" | tail -20 | sed 's/^/     /'; fi

echo "i18n-check: $pass passed, $failed failed"
((failed == 0))
