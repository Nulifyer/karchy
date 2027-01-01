#!/bin/bash
# packaging/ci/publish's three stages on a made-up repository, with a
# stand-in gh, a stand-in packaging/build and a signing key made here: the
# build stage refuses the signing key and the token, the release stage signs
# what the build made (and only what needs it), uploads only what changed,
# never a link, and moves the channel's tag; nightly's older commit and a
# channel ahead of the version are left alone; the daily rebuild builds from
# the released commit beside the checkout. And release.yml hands the key to
# the release step alone.
# Usage: tests/publish.sh [repo root]
set -uo pipefail
root=$(realpath "${1:-.}")
for tool in gpg git jq sha256sum; do
  command -v "$tool" >/dev/null || { echo "publish: skip (no $tool here)"; exit 0; }
done
tmp=$(mktemp -d)
trap 'GNUPGHOME=$tmp/gpg-make gpgconf --kill all 2>/dev/null; GNUPGHOME=$tmp/gpg-run gpgconf --kill all 2>/dev/null; rm -rf "$tmp"' EXIT
pass=0 failures=0
check() { if [[ $2 == "$3" ]]; then pass=$((pass + 1)); else failures=$((failures + 1)); printf 'FAIL: %s:\n--- got\n%s\n--- want\n%s\n' "$1" "$2" "$3"; fi; }
has() { if grep -qF -- "$3" <<<"$2"; then pass=$((pass + 1)); else failures=$((failures + 1)); printf 'FAIL: %s: no [%s] in:\n%s\n' "$1" "$3" "$2"; fi; }
hasnt() { if ! grep -qF -- "$3" <<<"$2"; then pass=$((pass + 1)); else failures=$((failures + 1)); printf 'FAIL: %s: [%s] in:\n%s\n' "$1" "$3" "$2"; fi; }

export FAKE=$tmp/fake
mkdir -p "$FAKE/assets" "$tmp/bin" "$tmp/gpg-make" "$tmp/gpg-run"
chmod 700 "$tmp/gpg-make" "$tmp/gpg-run"

# gh: a channel's release is the folder $FAKE/assets/<release>.
cat >"$tmp/bin/gh" <<'GH'
#!/bin/bash
echo "$*" >>"$FAKE/calls"
# $FAKE/down: how many calls GitHub doesn't answer from here on.
down=$(cat "$FAKE/down" 2>/dev/null || echo 0)
if ((down > 0)); then
  echo $((down - 1)) >"$FAKE/down"
  echo 'Post "https://api.github.com/graphql": connect: connection refused' >&2
  exit 1
fi
case "$1 $2" in
  "release view")
    [[ -d $FAKE/assets/$3 ]] || { echo "release not found" >&2; exit 1; }
    case "$*" in
      *"length"*) find "$FAKE/assets/$3" -type f | wc -l ;;
      *".assets[].name"*) ls "$FAKE/assets/$3" ;;
    esac
    ;;
  "release create") mkdir -p "$FAKE/assets/$3" ;;
  "release download") cp -a "$FAKE/assets/$3/." "$5/" ;;
  "release upload")
    release=$3
    shift 3
    # As gh does: every old file goes before any new one is uploaded.
    for file in "$@"; do rm -f "$FAKE/assets/$release/${file##*/}"; done
    # $FAKE/refuse: "<name> <times>", a file GitHub answers with a 500.
    read -r refused times < <(cat "$FAKE/refuse" 2>/dev/null)
    if ((${times:-0} > 0)) && [[ " ${*##*/} " == *" $refused "* ]]; then
      echo "$refused $((times - 1))" >"$FAKE/refuse"
      echo "HTTP 500" >&2
      exit 1
    fi
    for file in "$@"; do
      [[ $file == --clobber ]] && continue
      cp "$file" "$FAKE/assets/$release/"
      echo "${file##*/}" >>"$FAKE/uploaded"
    done
    ;;
  "release delete-asset") rm -f "$FAKE/assets/$3/$4"; echo "$4" >>"$FAKE/deleted" ;;
  "api --method") echo "$*" | grep -o 'refs/tags/[a-z-]* -f sha=[0-9a-f]*' >>"$FAKE/tags" ;;
esac
exit 0
GH
printf '#!/bin/bash\n' >"$tmp/bin/sleep"
command -v vercmp >/dev/null || cat >"$tmp/bin/vercmp" <<'V'
#!/bin/bash
[[ $1 == "$2" ]] && { echo 0; exit; }
[[ $(printf '%s\n%s\n' "$1" "$2" | sort -V | head -n 1) == "$1" ]] && echo -1 || echo 1
V
chmod +x "$tmp/bin"/*
export PATH="$tmp/bin:$PATH"

# The signing key, made in one keyring and handed over as the secret is.
GNUPGHOME=$tmp/gpg-make gpg --batch --quiet --passphrase '' --quick-generate-key 'karchy test' ed25519 sign never 2>/dev/null
key_id=$(GNUPGHOME=$tmp/gpg-make gpg --batch --list-secret-keys --with-colons 2>/dev/null | awk -F: '$1 == "fpr" { print $10; exit }')
key=$(GNUPGHOME=$tmp/gpg-make gpg --batch --armor --export-secret-keys "$key_id" 2>/dev/null)
[[ -n $key_id && -n $key ]] || { echo "publish: skip (gpg made no key here)"; exit 0; }
good() { GNUPGHOME=$tmp/gpg-make gpg --batch --quiet --verify "$1.sig" "$1" 2>/dev/null && echo good || echo bad; }

# The repository: the script under test, and a packaging/build that does what
# $FAKE/plan says ("write NAME TEXT" a line) and rewrites the database
# unsigned when it wrote a package, as repo-add does.
git init -q -b main "$tmp/repo" && cd "$tmp/repo" || exit 1
git config user.name t && git config user.email t@t
mkdir -p packaging/ci packaging/share-themes packaging/pkgbuilds/native
cp "$root/packaging/ci/publish" packaging/ci/
echo "arch=('x86_64')" >packaging/pkgbuilds/native/PKGBUILD
cat >packaging/build <<'B'
#!/bin/bash
repo="" version=""
args=("$@")
for ((i = 0; i < $#; i++)); do
  [[ ${args[i]} == --repo ]] && repo=${args[i + 1]}
  [[ ${args[i]} == --version ]] && version=${args[i + 1]}
done
{ echo "args: $*"; echo "in: $PWD"; env | grep -E '^(GH_TOKEN|GITHUB_TOKEN|KARCHY_SIGNING_KEY)=' || echo "no secrets"; } >>"$FAKE/built"
wrote=false
while read -r verb name text; do
  [[ $verb == write ]] || continue
  echo "$text" >"$repo/$name"
  wrote=true
done <"$FAKE/plan"
if $wrote; then
  date +%s%N >"$repo/karchy.db.tar.gz"
  date +%s%N >"$repo/karchy.files.tar.gz"
  rm -f "$repo/karchy.db.tar.gz.sig" "$repo/karchy.files.tar.gz.sig"
fi
printf 'VERSION=%s\nCOMMIT=%s\n' "${version:-0.1.0.r1}" "$(git rev-parse HEAD)" >"$repo/release"
B
# shellcheck disable=SC2016  # the stand-in's own $2
printf '#!/bin/bash\necho themes >"$2/karchy-themes.tar.gz"\n' >packaging/share-themes/build
chmod +x packaging/build packaging/share-themes/build
echo /out/ >.gitignore
git add -A && git commit -q -m one
c1=$(git rev-parse HEAD)

stage() { # stage NAME ARGS...: one stage as release.yml runs it
  local name=$1
  shift
  case $name in
    fetch) env -u KARCHY_SIGNING_KEY KARCHY_BUILD_ENV=test GH_TOKEN=token GH_REPO=o/karchy packaging/ci/publish fetch "$@" 2>&1 ;;
    build) env -u KARCHY_SIGNING_KEY -u GH_TOKEN -u GITHUB_TOKEN KARCHY_BUILD_ENV=test packaging/ci/publish build "$@" 2>&1 ;;
    release) KARCHY_BUILD_ENV=test GH_TOKEN=token GH_REPO=o/karchy GNUPGHOME=$tmp/gpg-run KARCHY_SIGNING_KEY=$key \
      KARCHY_SIGNING_KEY_ID=$key_id packaging/ci/publish release "$@" 2>&1 ;;
  esac
}
run() { : >"$FAKE/uploaded"; : >"$FAKE/deleted"; stage fetch "$@" && stage build "$@" && stage release "$@"; }
uploaded() { LC_ALL=C sort "$FAKE/uploaded" | paste -sd" "; }

# --- The build stage holds nothing --------------------------------------------
echo "write a-1-any.pkg.tar.zst one" >"$FAKE/plan"
stage fetch nightly >/dev/null
out=$(KARCHY_BUILD_ENV=test GH_TOKEN=token packaging/ci/publish build nightly 2>&1); status=$?
check "the build stage refuses GitHub's token" "$status" 1
has "and says so" "$out" "the build stage runs without the signing key and GitHub's token"
out=$(KARCHY_BUILD_ENV=test KARCHY_SIGNING_KEY=$key packaging/ci/publish build nightly 2>&1); status=$?
check "and the signing key" "$status" 1
check "nothing was built by then" "$(cat "$FAKE/built" 2>/dev/null)" ""

# --- A first publish ----------------------------------------------------------
out=$(run nightly); status=$?
check "a first nightly publish succeeds" "$status" 0
has "the build ran with neither secret" "$(cat "$FAKE/built")" "no secrets"
a=out/repo-nightly/a-1-any.pkg.tar.zst
check "the package is signed with the key" "$(good $a)" good
check "and both databases" "$(good out/repo-nightly/karchy.db.tar.gz) $(good out/repo-nightly/karchy.files.tar.gz)" "good good"
check "everything is uploaded, the database under pacman's names too" "$(uploaded)" \
  "a-1-any.pkg.tar.zst a-1-any.pkg.tar.zst.sig history karchy-themes.tar.gz karchy.db karchy.db.sig karchy.db.tar.gz karchy.db.tar.gz.sig karchy.files karchy.files.sig karchy.files.tar.gz karchy.files.tar.gz.sig release"
check "packages go up before the database" "$(grep -n -m1 -x 'a-1-any.pkg.tar.zst.sig' "$FAKE/uploaded" | cut -d: -f1 | awk '{ print ($1 < 4) }')" 1
has "the channel's tag moves to the commit" "$(cat "$FAKE/tags")" "refs/tags/repo-nightly -f sha=$c1"
has "nightly's history names it" "$(cat out/repo-nightly/history)" "$c1"
hasnt "the key is in no file of the repository" "$(cat out/repo-nightly/* 2>/dev/null | tr -d '\0')" "PRIVATE KEY"

# --- GitHub doesn't answer ----------------------------------------------------
: >"$FAKE/calls"
echo 2 >"$FAKE/down"
out=$(stage fetch nightly); status=$?
check "a dropped connection is tried again" "$status" 0
check "and the channel's packages are there" "$([[ -f $a ]] && echo yes)" yes
echo 9 >"$FAKE/down"
out=$(stage fetch nightly); status=$?
echo 0 >"$FAKE/down"
check "a GitHub that stays away fails the job" "$status" 1
has "and it says so" "$out" "repo-nightly couldn't be read from GitHub, 4 tries"
hasnt "an unanswered question never makes a release" "$(cat "$FAKE/calls")" "release create"

# --- A second commit: only what changed -----------------------------------------
echo two >file && git add -A && git commit -q -m two
c2=$(git rev-parse HEAD)
echo "write b-1-any.pkg.tar.zst two" >"$FAKE/plan"
sig_before=$(sha256sum "$FAKE/assets/repo-nightly/a-1-any.pkg.tar.zst.sig")
out=$(run nightly)
check "a package the build left alone keeps its signature" "$(sha256sum "$FAKE/assets/repo-nightly/a-1-any.pkg.tar.zst.sig")" "$sig_before"
check "only the new package, the database, the release file and the history go up" "$(uploaded)" \
  "b-1-any.pkg.tar.zst b-1-any.pkg.tar.zst.sig history karchy.db karchy.db.sig karchy.db.tar.gz karchy.db.tar.gz.sig karchy.files karchy.files.sig karchy.files.tar.gz karchy.files.tar.gz.sig release"
check "the rewritten database is signed again" "$(good out/repo-nightly/karchy.db.tar.gz)" good

# --- A file rewritten under an old signature, and a link ------------------------
echo three >file && git add -A && git commit -q -m three
c3=$(git rev-parse HEAD)
echo "write a-1-any.pkg.tar.zst changed" >"$FAKE/plan"
stage fetch nightly >/dev/null && stage build nightly >/dev/null
ln -s /etc/passwd out/repo-nightly/evil-1-any.pkg.tar.zst
: >"$FAKE/uploaded"
out=$(stage release nightly)
check "a package whose signature no longer fits is signed again" "$(good $a)" good
hasnt "a link among the files is not uploaded" "$(uploaded)" "evil"
check "or signed" "$(find out/repo-nightly -name 'evil*.sig' | wc -l)" 0
rm -f out/repo-nightly/evil-1-any.pkg.tar.zst

# --- GitHub fails in the middle of an upload ------------------------------------
live=$FAKE/assets/repo-nightly
echo "write a-1-any.pkg.tar.zst again
write karchy.versions a-again" >"$FAKE/plan"
echo "karchy.db 1" >"$FAKE/refuse"
out=$(run nightly); status=$?
check "an upload GitHub refuses once is tried again" "$status" 0
check "and the database is there, signed" "$(good "$live/karchy.db")" good
check "karchy.versions follows the database" \
  "$(grep -xE 'karchy\.db|karchy\.versions' "$FAKE/uploaded" | paste -sd" ")" "karchy.db karchy.versions"
echo "write a-1-any.pkg.tar.zst more
write karchy.versions a-more" >"$FAKE/plan"
echo "karchy.db 4" >"$FAKE/refuse"
out=$(run nightly); status=$?
check "one it keeps refusing fails the job" "$status" 1
has "and it says so" "$out" "karchy.db couldn't be uploaded to repo-nightly, 4 tries"
check "only that file is missing" "$(cd "$live" && printf '%s\n' karchy.db* karchy.files* | paste -sd" ")" \
  "karchy.db.sig karchy.db.tar.gz karchy.db.tar.gz.sig karchy.files karchy.files.sig karchy.files.tar.gz karchy.files.tar.gz.sig"
check "karchy.versions still says what the database holds" "$(<"$live/karchy.versions")" a-again
: >"$FAKE/plan"
out=$(run nightly); status=$?
check "the next run succeeds with nothing to build" "$status" 0
has "and says what it puts back" "$out" "repo-nightly lacks karchy.db;"
check "the database is back" "$(good "$live/karchy.db") $(cmp "$live/karchy.db" "$live/karchy.db.tar.gz" && echo same)" "good same"
rm "$live"/karchy.db*
out=$(run nightly)
check "a database lost under every name comes back from karchy.files" \
  "$(good "$live/karchy.db") $(cmp "$live/karchy.db" "$live/karchy.files" && echo same)" "good same"
rm "$live"/karchy.db* "$live"/karchy.files*
out=$(stage fetch nightly); status=$?
check "packages with no database at all stop the run" "$status" 1
has "and it says so" "$out" "has packages and no copy of karchy.db to restore"
cp out/repo-nightly/*.pkg.tar.zst "$live/" 2>/dev/null
date +%s%N | tee "$live/karchy.db.tar.gz" >"$live/karchy.files.tar.gz"
out=$(run nightly)

# --- Nothing to do ------------------------------------------------------------
git checkout -q --detach "$c2"
: >"$FAKE/built"
out=$(run nightly); status=$?
check "an older commit than nightly holds is left alone" "$status" 0
has "each stage says why" "$out" "nightly already has $c3, which contains ${c2:0:7}; leaving it as it is"
check "and nothing is built or uploaded" "$(cat "$FAKE/built")$(uploaded)" ""
git checkout -q main
printf 'VERSION=0.3.0\nCOMMIT=%s\n' "$c1" >"$FAKE/assets/repo-stable.release"
mkdir -p "$FAKE/assets/repo-stable" && mv "$FAKE/assets/repo-stable.release" "$FAKE/assets/repo-stable/release"
out=$(run stable --version 0.2.9)
has "a channel ahead of the version is left alone" "$out" "stable is already at 0.3.0, ahead of 0.2.9; leaving it as it is"
check "with nothing uploaded" "$(uploaded)" ""

# --- A tag's release, and the daily rebuild -----------------------------------------
: >"$FAKE/built"
echo "write a-2-any.pkg.tar.zst stable" >"$FAKE/plan"
out=$(run stable --version 0.3.1)
has "a tag's release builds with its version" "$(cat "$FAKE/built")" "--version 0.3.1"
has "and moves stable's tag" "$(cat "$FAKE/tags")" "refs/tags/repo-stable -f sha=$c3"
check "stable keeps no history" "$(find out/repo-stable -name history | wc -l)" 0
echo four >file && git add -A && git commit -q -m four
: >"$FAKE/built"
echo "write n-1-x86_64.pkg.tar.zst native" >"$FAKE/plan"
out=$(run stable --native-only); status=$?
check "the daily rebuild succeeds" "$status" 0
has "it builds in the released commit's tree, beside the checkout" "$(cat "$FAKE/built")" "in: $tmp/repo/out/src-stable"
check "which is that commit" "$(git -C out/src-stable rev-parse HEAD)" "$c3"
has "the native packages only, at the channel's version" "$(cat "$FAKE/built")" "--native --version 0.3.1 native"
check "the checkout itself stays where it was" "$(git rev-parse --abbrev-ref HEAD)" main
check "its package is signed and uploaded" "$(good out/repo-stable/n-1-x86_64.pkg.tar.zst) $(grep -c '^n-1-x86_64.pkg.tar.zst$' "$FAKE/uploaded")" "good 1"
check "and stable's tag stays on the released commit" "$(tail -n 1 "$FAKE/tags")" "refs/tags/repo-stable -f sha=$c3"

# --- release.yml: who is handed what --------------------------------------------
yml=$root/.github/workflows/release.yml
check "release.yml takes the signing key from the secret in the release steps alone" \
  "$(grep -c 'secrets.KARCHY_SIGNING_KEY' "$yml") $(grep -B3 'secrets.KARCHY_SIGNING_KEY' "$yml" | grep -c 'name: Sign and publish')" "2 2"
build_line=$(grep -E '^  build: ' "$yml")
check "its build step passes nothing into the container" "$(grep -c -- '--env\|--writable' <<<"$build_line")" 0
has "and runs the build stage" "$build_line" "packaging/ci/publish build"
hasnt "its fetch step has no key" "$(grep -E '^  fetch: ' "$yml")" "KARCHY_SIGNING_KEY"

echo "publish: $pass passed, $failures failed"
((failures == 0))
