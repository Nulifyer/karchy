#!/bin/bash
# tools/lint on a made-up tree: each check finds the fault planted for it and
# passes the clean file beside it; which files count as shell scripts, and
# with which rules; D-Bus activation files and .wants links among the units.
# A check whose program isn't installed here is skipped (CI installs them
# all, and tools/lint fails there on a skip).
# Usage: tests/lint.sh [repo root]
set -uo pipefail
root=$(realpath "${1:-.}")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
pass=0 failures=0
has() { if grep -qF -- "$2" <<<"$3"; then pass=$((pass + 1)); else failures=$((failures + 1)); echo "FAIL: $1: no [$2] in:"; sed 's/^/    /' <<<"$3"; fi; }
hasnt() { if ! grep -qF -- "$2" <<<"$3"; then pass=$((pass + 1)); else failures=$((failures + 1)); echo "FAIL: $1: [$2] is there:"; sed 's/^/    /' <<<"$3"; fi; }
have() { command -v "$1" >/dev/null; }
lint() { env -u CI "$root/tools/lint" --root "$tree" "$@" 2>&1; }

tree=$tmp/tree
mkdir -p "$tree"/{bin,tests,migrations/user,system/sudoers.d,system/polkit/rules.d,system/udev,default/systemd/user/graphical-session.target.wants,system/systemd/system,packaging/pkgbuilds/x,.github/workflows}
git -C "$tree" init -q

# ---- shell: a #! script, a migration without one, a sourced sh file, a PKGBUILD, a test
cat >"$tree/bin/good" <<'EOF'
#!/bin/bash
name=$1
echo "$name"
EOF
cat >"$tree/bin/glob-compare" <<'EOF'
#!/bin/bash
a=$1 b=$2
[[ $a == $b ]] && echo same
EOF
cat >"$tree/bin/not-shell" <<'EOF'
#!/usr/bin/python3
print("$unquoted")
EOF
# No #!: bash, as karchy-migrate runs it.
printf 'files=(a b)\necho $files\n' >"$tree/migrations/user/1-x.sh"
# A directive names the shell: in sh, arrays are an error.
printf '# shellcheck shell=sh\nx=(a b)\n' >"$tree/system/profile.sh"
# makepkg reads these variables and sets srcdir.
printf 'pkgname=x\npkgver=1\npackage() {\n  cd "$srcdir"\n}\n' >"$tree/packaging/pkgbuilds/x/PKGBUILD"
# A test's variable for code it sources isn't "unused"; a style note isn't reported.
printf '#!/bin/bash\nFOR_SOURCED=1\necho $1\n' >"$tree/tests/t.sh"
# The same note outside tests/ is.
printf '#!/bin/bash\necho $1\n' >"$tree/bin/unquoted"

# ---- data
printf '{"a": 1}\n' >"$tree/good.json"
printf '{"a": 1,}\n' >"$tree/bad.json"
printf '{\n  // a comment\n  "a": "http://x", /* and one */ "b": 2\n}\n' >"$tree/good.jsonc"
printf '{\n  // a comment\n  "a": 1\n  "b": 2\n}\n' >"$tree/bad.jsonc"
printf 'a = 1\n' >"$tree/good.toml"
printf 'a = 1\na = 2\n' >"$tree/bad.toml"
printf '<policyconfig><action id="x"/></policyconfig>\n' >"$tree/good.policy"
printf '<policyconfig><action id="x"></policyconfig>\n' >"$tree/bad.policy"
printf 'print(1)\n' >"$tree/good.py"
printf 'def f(:\n' >"$tree/bad.py"
printf '#!/usr/bin/env python3\nif True\n' >"$tree/bin/bad-python"
printf 'local x = 1\nreturn x\n' >"$tree/good.lua"
printf 'local x = \n' >"$tree/bad.lua"

# ---- units
cat >"$tree/system/systemd/system/good.service" <<'EOF'
[Unit]
Description=good
[Service]
Type=oneshot
ExecStart=/usr/bin/karchy-not-in-ci
EOF
cat >"$tree/system/systemd/system/bad.service" <<'EOF'
[Unit]
Description=bad
[Service]
ExecStart=/bin/true
RestartSec=soon
Colour=blue
EOF
cat >"$tree/system/systemd/system/tmpl@.service" <<'EOF'
[Unit]
Description=template %i
[Service]
ExecStart=/bin/true %i
Colour=red
EOF
cat >"$tree/default/systemd/user/session.service" <<'EOF'
[Unit]
Description=user
[Service]
ExecStart=/bin/true
[Install]
WantedBy=graphical-session.target
EOF
ln -s ../session.service "$tree/default/systemd/user/graphical-session.target.wants/session.service"
ln -s ../gone.service "$tree/default/systemd/user/graphical-session.target.wants/gone.service"
# A D-Bus activation file shares the suffix.
printf '[D-BUS Service]\nName=org.example\nExec=/bin/true\n' >"$tree/system/org.example.service"

# ---- desktop, udev, polkit, sudoers, workflows
printf '[Desktop Entry]\nType=Application\nName=Good\nExec=true\n' >"$tree/good.desktop"
printf '[Desktop Entry]\nName=Bad\nExec=true\n' >"$tree/bad.desktop"
printf 'ACTION=="add", SUBSYSTEM=="block", ATTR{queue/scheduler}="none"\n' >"$tree/system/udev/60-good.rules"
printf 'ACTION=="add", SUBSYSTEM=="block" ATTR{queue/scheduler}="none"\n' >"$tree/system/udev/61-bad.rules"
printf 'polkit.addRule(function (action, subject) {\n  return polkit.Result.NOT_HANDLED;\n});\n' >"$tree/system/polkit/rules.d/50-good.rules"
printf 'polkit.addRule(function (action, subject) {\n  return polkit.Result.YES;\n);\n' >"$tree/system/polkit/rules.d/51-bad.rules"
printf '%%wheel ALL=(root) NOPASSWD: /usr/bin/true\n' >"$tree/system/sudoers.d/good"
printf '%%wheel ALL=(root NOPASSWD: /usr/bin/true\n' >"$tree/system/sudoers.d/bad"
printf 'on: push\njobs:\n  a:\n    runs-on: ubuntu-latest\n    steps:\n      - run: "true"\n' >"$tree/.github/workflows/good.yml"
printf 'on: push\njobs:\n  a:\n    runs-on: ubuntu-latest\n    stepz:\n      - run: "true"\n' >"$tree/.github/workflows/bad.yml"

# An ignored file is not the tree's.
printf 'ignored.json\n' >"$tree/.gitignore"
printf '{' >"$tree/ignored.json"

if have shellcheck; then
  out=$(lint shell)
  has "shell: a pattern compare in a #! script" "bin/glob-compare:3:" "$out"
  has "...as shellcheck's own code" "[SC2053]" "$out"
  hasnt "shell: a clean script" "bin/good:" "$out"
  hasnt "shell: a python script is not shell" "bin/not-shell" "$out"
  has "shell: a migration without #! is bash (an array used as a string)" "migrations/user/1-x.sh:2:" "$out"
  has "shell: a directive's shell is used" "system/profile.sh:2:" "$out"
  hasnt "shell: a PKGBUILD's makepkg variables and its cd" "packaging/pkgbuilds/x/PKGBUILD" "$out"
  hasnt "shell: tests/ at warning level, their variables for sourced code" "tests/t.sh" "$out"
  has "shell: info level outside tests/" "bin/unquoted:2:" "$out"
fi

out=$(lint json)
has "json: a trailing comma" "bad.json:1:" "$out"
has "jsonc: a missing comma, on its line once comments are gone" "bad.jsonc:4:" "$out"
hasnt "json: a clean file" "good.json" "$out"
hasnt "jsonc: comments, and // inside a string" "good.jsonc" "$out"
hasnt "json: an ignored file" "ignored.json" "$out"

out=$(lint toml)
has "toml: a key twice" "bad.toml:2:" "$out"
hasnt "toml: a clean file" "good.toml" "$out"

out=$(lint xml)
has "xml: an unclosed tag" "bad.policy:1:" "$out"
hasnt "xml: a clean file" "good.policy" "$out"

out=$(lint python)
has "python: a syntax error" "bad.py:1:" "$out"
has "python: a #! python script" "bin/bad-python:2:" "$out"
hasnt "python: a clean file" "good.py" "$out"

if have luac; then
  out=$(lint lua)
  has "lua: a syntax error" "bad.lua:" "$out"
  hasnt "lua: a clean file" "good.lua" "$out"
fi

if have systemd-analyze; then
  out=$(lint units)
  has "units: an unknown key" "system/systemd/system/bad.service:6:1: Unknown key" "$out"
  has "units: a value that doesn't parse" "system/systemd/system/bad.service:5:1: Failed to parse" "$out"
  has "units: a template, checked as an instance" "system/systemd/system/tmpl@.service:5:1: Unknown key" "$out"
  hasnt "units: a command this machine lacks is not reported" "karchy-not-in-ci" "$out"
  hasnt "units: a clean system unit" "good.service" "$out"
  hasnt "units: a clean user unit" "default/systemd/user/session.service:" "$out"
  hasnt "units: a .wants link to a unit in the tree" "graphical-session.target.wants/session.service" "$out"
  has "units: a .wants link to nothing" "graphical-session.target.wants/gone.service:1:1: links to ../gone.service" "$out"
  hasnt "units: a D-Bus activation file is not a unit" "org.example.service" "$out"
fi

if have desktop-file-validate; then
  out=$(lint desktop)
  has "desktop: no Type" "bad.desktop:1:1:" "$out"
  hasnt "desktop: a clean file" "good.desktop" "$out"
fi

if have udevadm; then
  out=$(lint udev)
  has "udev: a missing comma" "system/udev/61-bad.rules:1:" "$out"
  hasnt "udev: a clean rule" "60-good.rules" "$out"
  hasnt "udev: polkit's rules are not udev's" "50-good.rules" "$out"
fi

if have node; then
  out=$(lint polkit)
  has "polkit: a syntax error" "system/polkit/rules.d/51-bad.rules:" "$out"
  hasnt "polkit: a clean rule" "50-good.rules" "$out"
  hasnt "polkit: udev's rules are not polkit's" "60-good.rules" "$out"
fi

if have visudo; then
  out=$(lint sudoers)
  has "sudoers: a syntax error" "system/sudoers.d/bad:" "$out"
  hasnt "sudoers: a clean drop-in" "system/sudoers.d/good:" "$out"
fi

if have actionlint; then
  out=$(lint workflows)
  has "workflows: an unknown key" ".github/workflows/bad.yml:" "$out"
  hasnt "workflows: a clean workflow" "good.yml" "$out"
fi

# The whole run: exit 1 with a count; a clean tree exits 0.
out=$(lint json)
has "a problem: the count" "lint: " "$out"
lint json >/dev/null
[[ $? == 1 ]] && pass=$((pass + 1)) || { failures=$((failures + 1)); echo "FAIL: a problem: exit 1"; }
rm "$tree/bad.json" "$tree/bad.jsonc"
lint json >/dev/null
[[ $? == 0 ]] && pass=$((pass + 1)) || { failures=$((failures + 1)); echo "FAIL: a clean tree: exit 0"; }
out=$(lint nosuch)
has "an unknown check" "no check nosuch" "$out"
# Under CI a skipped check fails the run.
mkdir "$tmp/path" && ln -s "$(command -v git)" "$tmp/path/git"
out=$(PATH=$tmp/path CI=true "$(command -v python3)" "$root/tools/lint" --root "$tree" shell 2>&1)
[[ $? == 1 ]] && pass=$((pass + 1)) || { failures=$((failures + 1)); echo "FAIL: CI: a skipped check fails"; }
has "...and says which" "skipped shell (shellcheck is not installed)" "$out"

echo "lint: $pass passed, $failures failed"
((failures == 0))
