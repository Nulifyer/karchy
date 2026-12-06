#!/bin/bash
# tools/i18n-coverage on made-up catalogs: what it counts and finds per
# language, which findings --check fails on (structure, never what is
# missing or stale), --stamp and --todo, then the repository's own languages.

set -uo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
tool=$root/tools/i18n-coverage
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
pass=0 failed=0
ok() { echo "ok   $1"; pass=$((pass + 1)); }
bad() { echo "FAIL $1"; failed=$((failed + 1)); }
is() { if [[ $2 == "$3" ]]; then ok "$1"; else bad "$1: got [$2] want [$3]"; fi; }
has() { if grep -qF -- "$3" <<<"$2"; then ok "$1"; else bad "$1: no [$3] in [${2:0:600}]"; fi; }
lacks() { if grep -qF -- "$3" <<<"$2"; then bad "$1: [$3] is there"; else ok "$1"; fi; }

# A made-up tree: English with a string, a placeholder, a plural entry and a
# menu row; French (one, many, other) and Japanese (other) translating it.
tree=$t/tree
mkdir -p "$tree/default/i18n/en" "$tree/default/i18n/fr" "$tree/default/i18n/ja"
cp "$root/default/i18n/plural.jq" "$tree/default/i18n/"
cat >"$tree/default/i18n/locales.json" <<'EOF'
{
  "en": {"name": "English", "englishName": "English"},
  "fr": {"name": "Français", "englishName": "French"},
  "ja": {"name": "日本語", "englishName": "Japanese"},
  "de": {"name": "Deutsch", "englishName": "German"}
}
EOF
cat >"$tree/default/i18n/en/shell.json" <<'EOF'
{
  "common.search": "Search",
  "network.joined": "Joined %1",
  "bluetooth.deviceCount": {"one": "%1 device", "other": "%1 devices"}
}
EOF
echo '{"update.later": "Later"}' >"$tree/default/i18n/en/cli.json"
echo '{"settings": {"label": "Settings", "description": "Change how it works"}}' >"$tree/default/i18n/en/menu.json"
french() {
  cat >"$tree/default/i18n/fr/shell.json" <<'EOF'
{
  "common.search": "Rechercher",
  "network.joined": "Connecté à %1",
  "bluetooth.deviceCount": {"one": "%1 appareil", "many": "%1 d’appareils", "other": "%1 appareils"}
}
EOF
  echo '{"update.later": "Plus tard"}' >"$tree/default/i18n/fr/cli.json"
  echo '{"settings": {"label": "Paramètres", "description": "Modifier son fonctionnement"}}' >"$tree/default/i18n/fr/menu.json"
}
french
echo '{"common.search": "検索", "bluetooth.deviceCount": {"other": "%1 台のデバイス"}}' >"$tree/default/i18n/ja/shell.json"
echo '{}' >"$tree/default/i18n/ja/cli.json"
echo '{"settings": {"label": "設定"}}' >"$tree/default/i18n/ja/menu.json"
cov() { "$tool" --root "$tree" "$@" 2>&1; }

# --- Counting -------------------------------------------------------------------
out=$(cov --summary)
has "a language with everything translated and nothing stamped" "$out" \
  "fr (French): 6/6 translated, 0 current  (shell 3/3  cli 1/1  menu 2/2); 0 missing, 0 stale, 6 unstamped, 0 error(s)"
has "...a partial one counts what it has" "$out" "ja (Japanese): 3/6 translated, 0 current  (shell 2/3  cli 0/1  menu 1/2); 3 missing"
has "...an entry without a folder is a language with nothing" "$out" "de (German): 0/6 translated"
out=$(cov --check)
is "--check: unstamped and missing aren't errors" "$?" "0"
has "...and it says why" "$out" "missing and stale units read in English"
out=$(cov ja)
has "a language's missing units are listed" "$out" "missing     cli:update.later"
has "...a menu field is a unit" "$out" "missing     menu:settings.description"

# --- Stamping and stale -------------------------------------------------------------
out=$(cov --stamp fr common.search shell:network.joined)
is "--stamp a key and a unit" "$?" "0"
has "...says how many" "$out" "fr: stamped 2 unit(s); 2 recorded"
want=$(printf '%s' "Search" | sha256sum | cut -c1-12)
is "...records the English's hash as Omarchy's manifest does" "$(jq -r '.["shell:common.search"]' "$tree/default/i18n/fr/translated-from.json")" "$want"
want=$(printf '%s' '{"one": "%1 device", "other": "%1 devices"}' | sha256sum | cut -c1-12)
cov --stamp fr bluetooth.deviceCount menu:settings.label menu:settings.description update.later >/dev/null
is "...a plural entry hashed as its JSON with sorted keys" "$(jq -r '.["shell:bluetooth.deviceCount"]' "$tree/default/i18n/fr/translated-from.json")" "$want"
has "every unit stamped is current" "$(cov --summary fr)" "6/6 translated, 6 current"
jq '.["common.search"] = "Find"' "$tree/default/i18n/en/shell.json" >"$t/en" && mv "$t/en" "$tree/default/i18n/en/shell.json"
out=$(cov fr)
has "English changed since: stale" "$out" "stale       shell:common.search"
cov --check fr >/dev/null
is "...which --check lets through" "$?" "0"
todo=$(cov --todo fr)
is "--todo gives the English and the old translation" "$(jq -c '.["shell:common.search"]' <<<"$todo")" \
  '{"why":["stale"],"english":"Find","translation":"Rechercher"}'
is "...and only what needs work" "$(jq -c 'keys' <<<"$todo")" '["shell:common.search"]'
is "--todo of a plural entry names the forms the language uses" "$(cov --todo ja | jq -c '.["cli:update.later"].english, (.["shell:bluetooth.deviceCount"].forms)')" \
  $'"Later"\n["other"]'
out=$(cov --stamp fr common.search)
has "stamping it again makes it current" "$(cov --summary fr)" "6 current"
out=$(cov --stamp ja update.later)
is "--stamp refuses a unit that isn't translated" "$?" "1"
has "...and says so" "$out" "not stamped: cli:update.later: not translated"
out=$(cov --stamp ja no.such.key)
has "...and a unit that doesn't exist" "$out" "no such unit: no.such.key"

# --- Structural errors: --check fails -----------------------------------------------
check_fails() { # <label> <file> <json> <expected finding>
  local saved
  saved=$(cat "$2")
  printf '%s\n' "$3" >"$2"
  out=$(cov --check)
  local status=$?
  printf '%s\n' "$saved" >"$2"
  is "$1: --check fails" "$status" "1"
  has "...naming it" "$out" "$4"
}
fr=$tree/default/i18n/fr/shell.json
check_fails "a placeholder English doesn't have" "$fr" \
  '{"network.joined": "Connecté à %2"}' "fr: placeholder shell:network.joined: has [%2], English has [%1]"
check_fails "a placeholder left out" "$fr" \
  '{"network.joined": "Connecté"}' "fr: placeholder shell:network.joined: has [], English has [%1]"
# A Windows share in the English (\\nas\media) is kept as it is: a lost
# backslash once turned "\\nas" into a line break.
encli=$tree/default/i18n/en/cli.json frcli=$tree/default/i18n/fr/cli.json
saved_en=$(cat "$encli") saved_fr=$(cat "$frcli")
printf '%s\n' '{"update.later": "Later", "files.share": "a share such as \\\\nas\\media"}' >"$encli"
printf '%s\n' '{"update.later": "Plus tard", "files.share": "un partage comme \\\nas\\media"}' >"$frcli"
out=$(cov --check); status=$?
is "a backslash word changed: --check fails" "$status" "1"
has "...naming it" "$out" 'fr: verbatim cli:files.share: lacks \\nas\media as English writes it'
printf '%s\n' '{"update.later": "Plus tard", "files.share": "un partage comme \\\\nas\\media"}' >"$frcli"
lacks "...kept as it is, it passes" "$(cov --check)" "verbatim"
printf '%s\n' "$saved_en" >"$encli"; printf '%s\n' "$saved_fr" >"$frcli"
check_fails "a plural entry without the forms French uses" "$fr" \
  '{"bluetooth.deviceCount": {"one": "%1 appareil", "other": "%1 appareils"}}' \
  "fr: plural shell:bluetooth.deviceCount: has forms one, other; fr uses one, many, other"
check_fails "a plural entry as a string" "$fr" \
  '{"bluetooth.deviceCount": "%1 appareils"}' "fr: plural shell:bluetooth.deviceCount: is a string"
check_fails "a string as a plural entry" "$fr" \
  '{"common.search": {"one": "a", "other": "b"}}' "fr: plural shell:common.search: is a plural entry; English's is a string"
# shellcheck disable=SC1112 # French's apostrophe, in single quotes
check_fails "a plural form with a %N its other lacks" "$fr" \
  '{"bluetooth.deviceCount": {"one": "%2 appareil", "many": "%1 d’appareils", "other": "%1 appareils"}}' \
  "fr: placeholder shell:bluetooth.deviceCount: one has [%2], beyond other's [%1]"
check_fails "an empty string" "$fr" '{"common.search": ""}' "fr: empty shell:common.search: is empty"
check_fails "a key English doesn't have" "$fr" '{"gone.key": "Parti"}' "fr: extra shell:gone.key: isn't in English's catalog"
check_fails "a catalog that isn't JSON" "$fr" '{"common.search": "Rechercher",}' "fr: invalid shell.json: isn't JSON"
check_fails "a menu row that isn't an object" "$tree/default/i18n/fr/menu.json" '{"settings": "Paramètres"}' \
  "fr: invalid menu:settings: isn't an object of label, title, description"
check_fails "Japanese with a form it doesn't use" "$tree/default/i18n/ja/shell.json" \
  '{"bluetooth.deviceCount": {"one": "%1 台", "other": "%1 台"}}' "ja: plural shell:bluetooth.deviceCount: has forms one, other; ja uses other"
mkdir "$tree/default/i18n/xx" && cp "$tree/default/i18n/ja/"*.json "$tree/default/i18n/xx/"
out=$(cov --check)
is "a folder locales.json doesn't describe: --check fails" "$?" "1"
has "...naming it" "$out" "xx: invalid locales.json: has no entry for xx"
rm -rf "$tree/default/i18n/xx"
# shellcheck disable=SC1112 # French's apostrophe, in single quotes
ok_plural='{"common.search": "Rechercher", "bluetooth.deviceCount": {"one": "un appareil", "many": "%1 d’appareils", "other": "%1 appareils"}}'
printf '%s\n' "$ok_plural" >"$fr"
cov --check >/dev/null
is "a form other than other may say the count as a word" "$?" "0"

# --- The glossary: a term said otherwise is for review, not an error ---------------
mkdir -p "$tree/tools/i18n-glossary"
printf '# comment\nenglish\ttranslation\tsource\tnote\nFind\tChercher\tWindows 11\t\nLater\tPlus tard\tWindows 11\t\n' \
  >"$tree/tools/i18n-glossary/fr.tsv"
out=$(cov --glossary fr)
is "--glossary lists a string that is a term and says something else" "$out" \
  'fr shell:common.search: "Find" is "Rechercher"; the glossary says "Chercher"'
has "...counted in the summary" "$(cov --summary fr)" "1 off the glossary"
cov --check >/dev/null
is "...and --check lets it through" "$?" "0"

# --- --json ---------------------------------------------------------------------
json=$(cov --json)
is "--json: counts and findings per language" "$(jq -c '.ja | [.total.shell, .translated.shell, (.missing | length), (.missing[0].unit)]' <<<"$json")" \
  '[3,2,3,"shell:network.joined"]'
is "...every kind present, empty or not" "$(jq -c '.fr | [has("stale"), has("unstamped"), has("extra"), has("placeholder"), has("plural"), has("empty"), has("invalid"), has("glossary")]' <<<"$json")" \
  '[true,true,true,true,true,true,true,true]'

# --- --stamp with no units: what changed since git's HEAD ----------------------------
french
cov --stamp fr common.search network.joined bluetooth.deviceCount update.later menu:settings.label menu:settings.description >/dev/null
git -C "$tree" init -q && git -C "$tree" add -A && git -C "$tree" -c user.name=t -c user.email=t@t commit -qm seed
jq '.["network.joined"] = "Rejoint %1"' "$fr" >"$t/fr" && mv "$t/fr" "$fr"
jq '.["network.joined"] = "Joined the network %1"' "$tree/default/i18n/en/shell.json" >"$t/en" && mv "$t/en" "$tree/default/i18n/en/shell.json"
has "an English change makes a unit stale" "$(cov fr)" "stale       shell:network.joined"
out=$(cov --stamp fr)
has "--stamp alone stamps what the translator changed" "$out" "fr: stamped 1 unit(s)"
lacks "...so it isn't stale" "$(cov fr)" "stale       shell:network.joined"
jq 'del(.["update.later"])' "$tree/default/i18n/en/cli.json" >"$t/en" && mv "$t/en" "$tree/default/i18n/en/cli.json"
cov --stamp fr common.search >/dev/null
is "...and drops the records of units English removed" "$(jq 'has("cli:update.later")' "$tree/default/i18n/fr/translated-from.json")" "false"

# --- The repository ---------------------------------------------------------------
out=$("$tool" --check 2>&1)
status=$?
is "the repository's languages have no structural error" "$status" "0"
((status == 0)) || echo "$out" | head -20

echo "i18n-coverage: $pass passed, $failed failed"
((failed == 0))
