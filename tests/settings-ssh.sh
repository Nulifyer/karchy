#!/bin/bash
# karchy-settings-ssh's own keys, in a made-up home with a private ssh-agent:
#  - status lists each key pair, and marks the one git signs commits with
#    (a file, ~ allowed, or the key itself)
#  - key delete takes a listed key out of the agent and deletes both files
#  - it refuses a path, a hidden name, a file that isn't a key, a key that
#    isn't there, and never follows a link out of ~/.ssh
# Usage: tests/settings-ssh.sh [repo root]
set -uo pipefail
root=$(realpath "${1:-.}")
tmp=$(mktemp -d)
agent_pid=""
trap '[[ -n $agent_pid ]] && kill "$agent_pid" 2>/dev/null; rm -rf "$tmp"' EXIT
pass=0 failures=0
check() { if [[ $2 == "$3" ]]; then pass=$((pass + 1)); else failures=$((failures + 1)); echo "FAIL: $1: got [$2] want [$3]"; fi; }

export KARCHY_PATH=$root HOME=$tmp/home PATH=$root/bin:/usr/bin:/bin
export GIT_CONFIG_GLOBAL=$tmp/gitconfig GIT_CONFIG_NOSYSTEM=1
unset XDG_CONFIG_HOME SSH_AUTH_SOCK
ssh=$HOME/.ssh
mkdir -p "$ssh" "$tmp/elsewhere"
chmod 700 "$ssh"
cmd() { karchy-settings-ssh "$@" 2>&1; }
keys() { karchy-settings-ssh status | jq -r '.keys[] | "\(.name) \(.private) \(.signing)"' | sort | tr '\n' ' '; }

ssh-keygen -q -t ed25519 -N "" -C "work laptop" -f "$ssh/id_ed25519"
ssh-keygen -q -t ed25519 -N "" -C "github" -f "$ssh/github"
ssh-keygen -q -t ed25519 -N "" -C "outside" -f "$tmp/elsewhere/kept"
cp "$tmp/elsewhere/kept.pub" "$ssh/public_only.pub"
echo "not a key" >"$ssh/notes.pub"
: >"$ssh/notes"

check "the keys" "$(keys)" "github.pub true false id_ed25519.pub true false public_only.pub false false "

# ---- the key git signs with --------------------------------------------------
# shellcheck disable=SC2088 # git expands the ~ itself; the test is that karchy does too
git config --global user.signingkey "~/.ssh/github.pub"
check "a signing key is not one until git signs with ssh" "$(keys)" "github.pub true false id_ed25519.pub true false public_only.pub false false "
git config --global gpg.format ssh
check "signing by ~ path" "$(keys)" "github.pub true true id_ed25519.pub true false public_only.pub false false "
git config --global user.signingkey "$ssh/id_ed25519"
check "signing by the private file" "$(keys)" "github.pub true false id_ed25519.pub true true public_only.pub false false "
git config --global user.signingkey "key::$(cut -d' ' -f1,2 "$ssh/github.pub")"
check "signing by the key itself" "$(keys)" "github.pub true true id_ed25519.pub true false public_only.pub false false "

# ---- refusals ----------------------------------------------------------------
for bad in "" "../elsewhere/kept.pub" "$tmp/elsewhere/kept.pub" ".hidden.pub" "notes.pub" "missing.pub" "id_ed25519" "authorized_keys"; do
  check "refuses [$bad]" "$(cmd key delete "$bad"; echo "exit $?")" "$(printf "There's no key named %s in ~/.ssh.\nexit 1" "$bad")"
done
check "a refused name deletes nothing" "$(find "$ssh" "$tmp/elsewhere" -type f | wc -l)" "9"

# ---- delete ------------------------------------------------------------------
eval "$(ssh-agent -s -a "$tmp/agent.sock")" >/dev/null
agent_pid=$SSH_AGENT_PID
ssh-add -q "$ssh/github" 2>/dev/null
ssh-add -q "$ssh/id_ed25519" 2>/dev/null
fp=$(ssh-keygen -lf "$ssh/github.pub" | cut -d' ' -f2)
check "the agent has it" "$(ssh-add -l | grep -c -- "$fp")" "1"

out=$(karchy-settings-ssh key delete github.pub)
check "delete prints the new status" "$(jq -r '[.keys[].name] | join(" ")' <<<"$out")" "id_ed25519.pub public_only.pub"
check "both files are gone" "$([[ -e $ssh/github || -e $ssh/github.pub ]] && echo there || echo gone)" "gone"
check "the agent forgot it" "$(ssh-add -l | grep -c -- "$fp")" "0"
check "the agent keeps the others" "$(ssh-add -l | wc -l)" "1"
check "deleted twice" "$(cmd key delete github.pub)" "There's no key named github.pub in ~/.ssh."

# A public half alone: only the .pub goes.
cmd key delete public_only.pub >/dev/null
check "a public half alone" "$([[ -e $ssh/public_only.pub ]] && echo there || echo gone)" "gone"
check "what it was copied from stays" "$([[ -f $tmp/elsewhere/kept && -f $tmp/elsewhere/kept.pub ]] && echo kept)" "kept"

# A link in ~/.ssh is taken out; what it points to stays.
ln -s "$tmp/elsewhere/kept" "$ssh/linked"
ln -s "$tmp/elsewhere/kept.pub" "$ssh/linked.pub"
cmd key delete linked.pub >/dev/null
check "the links are gone" "$([[ -e $ssh/linked || -L $ssh/linked || -L $ssh/linked.pub ]] && echo there || echo gone)" "gone"
check "their targets stay" "$([[ -f $tmp/elsewhere/kept && -f $tmp/elsewhere/kept.pub ]] && echo kept)" "kept"

# A file that can't be removed says why, and the key stays listed.
chmod 500 "$ssh"
# shellcheck disable=SC2088 # the message names ~ as people read it
check "a folder that can't change" "$(cmd key delete id_ed25519.pub)" "~/.ssh/id_ed25519: Permission denied."
chmod 700 "$ssh"
check "still listed" "$(karchy-settings-ssh status | jq -r '[.keys[].name] | join(" ")')" "id_ed25519.pub"

# Without an agent it still deletes.
unset SSH_AUTH_SOCK
cmd key delete id_ed25519.pub >/dev/null
check "no agent" "$([[ -e $ssh/id_ed25519 ]] && echo there || echo gone)" "gone"
check "the rest of ~/.ssh stays" "$(find "$ssh" -mindepth 1 | sort | tr '\n' ' ')" "$ssh/notes $ssh/notes.pub "

echo "passed: $pass, failed: $failures"
(( failures == 0 ))
