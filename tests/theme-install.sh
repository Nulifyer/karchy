#!/bin/bash
# karchy-theme-install --batch, as Settings › Appearance runs it, in a made-up
# home with local repositories and a stand-in karchy-theme-set:
#  - the reasons it refuses, one line each on stdout, exit 1
#  - a repository that is not a theme, and a name that is installed already or
#    comes with karchy, leave nothing behind
#  - a server that asks for a password is refused at once, never asked
#  - a theme is installed, applied, and its name printed
# Usage: tests/theme-install.sh [repo root]
set -uo pipefail
root=$(realpath "${1:-.}")
tmp=$(mktemp -d)
server=""
trap '[[ -n $server ]] && kill "$server" 2>/dev/null; rm -rf "$tmp"' EXIT
pass=0 failures=0
check() { if [[ $2 == "$3" ]]; then pass=$((pass + 1)); else failures=$((failures + 1)); echo "FAIL: $1: got [$2] want [$3]"; fi; }

export KARCHY_PATH=$root HOME=$tmp/home
unset XDG_CONFIG_HOME
mkdir -p "$HOME" "$tmp/stubs"
cat >"$tmp/stubs/karchy-theme-set" <<EOF
#!/bin/bash
echo "\$1" >>"$tmp/applied"
EOF
chmod +x "$tmp/stubs/karchy-theme-set"
export PATH=$tmp/stubs:$root/bin:/usr/bin:/bin
export GIT_CONFIG_GLOBAL=$tmp/gitconfig GIT_CONFIG_NOSYSTEM=1
git config --global init.defaultBranch main
git config --global user.name test
git config --global user.email test@example.invalid

themes=$HOME/.config/karchy/themes
install() { karchy-theme-install --batch "$@" 2>/dev/null; }
leftovers() { find "$themes" -mindepth 1 -maxdepth 1 -name '.*' 2>/dev/null | wc -l; }

repo() {
  local dir="$tmp/repos/$1"
  mkdir -p "$dir"
  shift
  (cd "$dir" && git init -q && for f in "$@"; do mkdir -p "$(dirname "$f")"; echo x >"$f"; done && git add -A && git commit -qm theme)
}

# ---- refusals before anything is downloaded -----------------------------------
check "no address" "$(install "")" "Type the git address of the theme's repository."
check "no address exits 1" "$(install ""; echo $?)" "$(printf "Type the git address of the theme's repository.\n1")"
check "a transport helper" "$(install 'ext::sh -c id')" "'ext::sh -c id' names a git option or transport helper, not a repository."
check "an option" "$(install '--upload-pack=id')" "'--upload-pack=id' names a git option or transport helper, not a repository."
check "a name that is no theme's" "$(install "file://$tmp/repos/..")" \
  "'file://$tmp/repos/..' doesn't name a theme repository (like https://github.com/someone/omarchy-name-theme)."

# ---- what the clone finds ----------------------------------------------------
check "nothing there" "$(install "file://$tmp/repos/omarchy-missing-theme.git")" "There's no git repository at that address."
repo omarchy-readme-theme README.md
check "not a theme" "$(install "file://$tmp/repos/omarchy-readme-theme")" "That repository isn't a theme: it has no colors.toml."
check "not a theme leaves nothing" "$(find "$themes" -mindepth 1 -maxdepth 1 2>/dev/null | wc -l)" "0"

repo omarchy-catppuccin-theme colors.toml
check "a theme karchy ships" "$(install "file://$tmp/repos/omarchy-catppuccin-theme")" "Catppuccin comes with karchy. Choose it with Change…"

repo omarchy-sea-salt-theme colors.toml backgrounds/1.png
check "installed" "$(install "file://$tmp/repos/omarchy-sea-salt-theme")" "Sea Salt"
check "installed in the themes folder" "$([[ -f $themes/sea-salt/colors.toml && -d $themes/sea-salt/.git ]] && echo yes)" "yes"
check "applied" "$(cat "$tmp/applied")" "sea-salt"
check "installed again" "$(install "file://$tmp/repos/omarchy-sea-salt-theme")" "Sea Salt is already installed. Choose it with Change…"
check "applied once" "$(wc -l <"$tmp/applied")" "1"

repo old-theme alacritty.toml
check "an older theme with only alacritty.toml" "$(install "file://$tmp/repos/old-theme")" "Old"
check "no clone left half-way" "$(leftovers)" "0"

# ---- nothing asks ------------------------------------------------------------
# A server that wants a password, and one that isn't there.
port=$(python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')
python3 - "$port" >/dev/null 2>&1 <<'PY' &
import http.server, sys
class H(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        self.send_response(401)
        self.send_header("WWW-Authenticate", 'Basic realm="git"')
        self.end_headers()
    def log_message(self, *a): pass
http.server.HTTPServer(("127.0.0.1", int(sys.argv[1])), H).serve_forever()
PY
server=$!
for _ in $(seq 50); do (exec 3<>"/dev/tcp/127.0.0.1/$port") 2>/dev/null && break; sleep 0.1; done
start=$SECONDS
check "a password is refused, not asked" "$(timeout 20 karchy-theme-install --batch "http://127.0.0.1:$port/someone/omarchy-private-theme.git" 2>/dev/null </dev/null)" \
  "That repository is private or not there. Check the address."
check "and at once" "$(( SECONDS - start < 15 ))" "1"
kill "$server" 2>/dev/null
server=""
check "a server that isn't there" "$(install "http://127.0.0.1:$port/someone/omarchy-gone-theme.git")" \
  "Couldn't reach 127.0.0.1. Check the address and the network."
check "still no clone left half-way" "$(leftovers)" "0"

# ---- the address as typed ----------------------------------------------------
eval "$(sed -n '/^with_scheme() {/,/^}/p' "$root/bin/karchy-theme-install")"
check "a web address without https" "$(with_scheme github.com/someone/omarchy-x-theme)" "https://github.com/someone/omarchy-x-theme"
check "an scp-style address stays" "$(with_scheme git@github.com:someone/omarchy-x-theme.git)" "git@github.com:someone/omarchy-x-theme.git"
check "an https address stays" "$(with_scheme https://github.com/someone/omarchy-x-theme)" "https://github.com/someone/omarchy-x-theme"

echo "passed: $pass, failed: $failures"
(( failures == 0 ))
