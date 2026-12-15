#!/bin/bash
# karchy ports (karchy-ports, D-366) against a stand-in ss, /proc, T3 Code
# and container list: one entry for a program on several addresses, the
# project a program runs in (a worktree counts as its repository), the chat
# that started it, containers and system services named, what another
# account's program shows, and a free port that is free.
# Usage: tests/ports.sh [repo root]
#
# Changes nothing on the machine: stand-in commands and a made-up /proc.
set -uo pipefail
root=$(realpath "${1:-.}")
command -v jq >/dev/null || { echo "ports: jq is needed"; exit 2; }
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
pass=0 failures=0
check() { if [[ $2 == "$3" ]]; then pass=$((pass + 1)); else failures=$((failures + 1)); echo "FAIL: $1: got [$2] want [$3]"; fi; }

mkdir -p "$tmp"/{bin,stand-in,proc,home/code/shop/web,home/code/shop/.git/worktrees/fix,home/trees/fix,home/plain}
cp "$root/bin/karchy-ports" "$tmp/bin/"
ln -s "$root/bin/karchy-i18n" "$tmp/bin/karchy-i18n"
export KARCHY_PATH=$root HOME=$tmp/home KARCHY_PORTS_PROC=$tmp/proc LC_ALL=C PATH=$tmp/stand-in:$PATH
export T3CODE_THREAD_ID=mine T3CODE_CLI_PATH=$tmp/stand-in/t3
unset KARCHY_LANGUAGE
ports() { "$tmp/bin/karchy-ports" "$@"; }
uid=$(id -u)

echo "gitdir: $tmp/home/code/shop/.git/worktrees/fix" >"$tmp/home/trees/fix/.git"
# process <pid> <folder> <chat or ""> <command...>
process() {
  local dir=$tmp/proc/$1
  mkdir -p "$dir"
  ln -s "$2" "$dir/cwd"
  ln -s "/usr/bin/$4" "$dir/exe"
  printf 'PATH=/usr/bin\0%s' "${3:+T3CODE_THREAD_ID=$3$'\n'}" | tr '\n' '\0' >"$dir/environ"
  shift 3
  printf '%s\0' "$@" >"$dir/cmdline"
}
process 100 "$tmp/home/code/shop/web" mine node server.js
process 200 "$tmp/home/trees/fix" other python3 -m http.server
process 300 "$tmp/home" "" t3
process 400 "$tmp/home/plain" gone bun run dev
process 500 / "" pasta

own="uid:$uid ino:1 sk:1 cgroup:/user.slice/user-$uid.slice/user@$uid.service/app.slice/run-1.scope <->"
cat >"$tmp/ss.txt" <<EOF
LISTEN 0 511 0.0.0.0:3000 0.0.0.0:* users:(("MainThread",pid=100,fd=1)) $own
LISTEN 0 511 [::]:3000 [::]:* users:(("MainThread",pid=100,fd=2)) $own
LISTEN 0 5 127.0.0.1:8000 0.0.0.0:* users:(("python3",pid=201,fd=3),("python3",pid=200,fd=3)) $own
LISTEN 0 5 127.0.0.1:3773 0.0.0.0:* users:(("t3",pid=300,fd=3)) $own
LISTEN 0 5 [::1]%lo:5173 [::]:* users:(("bun",pid=400,fd=3)) $own
LISTEN 0 5 127.0.0.1:5432 0.0.0.0:* users:(("pasta.avx2",pid=500,fd=3)) $own
LISTEN 0 128 0.0.0.0:22 0.0.0.0:* ino:2 sk:2 cgroup:/system.slice/sshd.service <->
LISTEN 0 4096 127.0.0.53%lo:53 0.0.0.0:* uid:0 ino:3 sk:3 cgroup:/system.slice/systemd-resolved.service <->
LISTEN 0 4096 127.0.0.54:53 0.0.0.0:* uid:0 ino:4 sk:4 cgroup:/system.slice/systemd-resolved.service <->
EOF
cat >"$tmp/stand-in/ss" <<EOF
#!/bin/bash
cat "$tmp/ss.txt"
EOF
cat >"$tmp/stand-in/t3" <<'EOF'
#!/bin/bash
case $3 in
  mine) echo '{"thread": {"title": "Fix the login page"}}' ;;
  other) echo '{"thread": {"title": "Cart totals"}}' ;;
  *) echo "no such thread" >&2; exit 1 ;;
esac
EOF
cat >"$tmp/bin/karchy-containers" <<'EOF'
#!/bin/bash
echo '{"containers": [
  {"name": "agent-pg", "state": "running", "project": "", "ports": [{"ip": "127.0.0.1", "host": 5432, "container": 5432, "proto": "tcp"}]},
  {"name": "old", "state": "exited", "project": "", "ports": [{"ip": "", "host": 8000, "container": 80, "proto": "tcp"}]}]}'
EOF
chmod +x "$tmp"/stand-in/* "$tmp/bin/karchy-containers"

check "the table" "$(ports)" "PORT  PROGRAM             PROJECT  STARTED BY                      ADDRESS
22    sshd                         sshd.service                    every address
53    systemd-resolved             systemd-resolved.service        127.0.0.53, 127.0.0.54
3000  node                shop     this chat (Fix the login page)  every address
3773  t3                                                           127.0.0.1
5173  bun                          a T3 Code chat                  ::1
5432  container agent-pg                                           127.0.0.1
8000  python3             shop     Cart totals                     127.0.0.1"
check "one port" "$(ports 8000)" "Port        8000
Program     python3 (pid 200)
Project     shop
Started by  Cart totals
Address     127.0.0.1
Folder      $tmp/home/trees/fix
Command     python3 -m http.server"
check "a folder in no repository" "$(ports 5173 --json | jq -c '.[0] | [.folder, .project]')" "[\"$tmp/home/plain\",null]"
check "the home folder is no project" "$(ports 3773 --json | jq -c '.[0] | [.folder, .project, .chat]')" "[null,null,null]"
check "json: both addresses in one entry" "$(ports 3000 --json | jq -c '[length, .[0].addresses, .[0].chat]')" \
  '[1,["0.0.0.0","::"],{"id":"mine","title":"Fix the login page","current":true}]'
check "json: another chat's" "$(ports 8000 --json | jq -c '.[0].chat')" '{"id":"other","title":"Cart totals","current":false}'
check "json: a container" "$(ports 5432 --json | jq -c '.[0].container')" '{"name":"agent-pg","project":null}'
check "json: root's program is its service" "$(ports 22 --json | jq -c '.[0] | [.program, .pid, .service, .user]')" '[null,null,"sshd.service","root"]'
check "a free port" "$(ports 4000; echo $?)" "Port 4000 is free.
0"
check "a free port, json" "$(ports 4000 --json)" "[]"
port=$(ports free)
check "free: in its range" "$((port >= 20000 && port < 32768))" "1"
for bad in 0 65536 http -1 "free --json" "1 2"; do
  # shellcheck disable=SC2086
  check "usage: $bad" "$(ports $bad >/dev/null 2>&1; echo $?)" "2"
done
printf '#!/bin/bash\necho broken >&2\nexit 1\n' >"$tmp/stand-in/ss"
check "ss fails: says so" "$(ports 2>&1; echo $?)" "The ports in use couldn't be read: broken

1"

echo "ports: $pass passed, $failures failed"
((failures == 0))
