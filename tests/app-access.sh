#!/bin/bash
# What an installed app needs for each person (D-204): what the root helper
# turns away, and what it says without root. Needs karchy's catalog in
# /usr/share/karchy (a karchy machine or test VM).
# Usage: tests/app-access.sh [helper]   (default /usr/lib/karchy/app-access)
# As a user: a malformed request exits 64, an id that isn't in the list or a
# name that isn't a person's 65, and a good request only fails for not being
# root (77): the request is judged first. `needs` answers with JSON. It
# never sends a good request as root. The full-control program is the same
# judge for `grant`, and app-packages' for `install` (a standard account's
# install of an app whose group amounts to root).
helper=${1:-/usr/lib/karchy/app-access}
fails=0
ok() { echo "ok   $1"; }
bad() { echo "FAIL $1"; fails=1; }
expect() {
  local name=$1 want=$2 code=0 out
  shift 2
  out=$("$helper" "$@" 2>/dev/null) || code=$?
  if ((code == want)) && [[ -z $out ]]; then ok "$name"; else bad "$name: exit $code (want $want), stdout [$out]"; fi
}

catalog=/usr/share/karchy/default/karchy/quick-install.json
[[ -f $catalog ]] || { echo "no catalog at $catalog: run this on a karchy machine"; exit 2; }
me=$(id -un)

expect "no request" 64
expect "an unknown verb" 64 give docker
expect "grant alone" 64 grant
expect "ranges alone" 64 ranges
expect "ranges for two" 64 ranges "$me" root
expect "a group as an id" 64 grant --groups
expect "a path as an id" 64 grant /etc/group
expect "an id in capitals" 64 grant Docker
expect "an id with shell text" 64 grant 'x;id'
expect "a name with shell text" 64 ranges 'x;id'
mapfile -t many < <(printf 'a%d\n' $(seq 1 65))
expect "65 ids" 64 grant "${many[@]}"
expect "an unknown id" 65 grant no-such-app
expect "an unknown id asked about" 65 needs no-such-app
expect "a good id after a bad one" 65 grant no-such-app docker
expect "ranges for root" 65 ranges root
expect "ranges for nobody's account" 65 ranges nosuchperson
if ((EUID != 0)); then
  expect "a good request, not as root" 77 grant docker
  expect "ranges, not as root" 77 ranges "$me"
  # The full-control program takes grant only, and is the same judge.
  full=${helper}-full-control
  if [[ -x $full ]]; then
    helper=$full
    expect "full control: a verb it doesn't take" 64 needs docker
    expect "full control: a bad id" 64 grant 'x;id'
    expect "full control: a removal" 64 remove docker
    expect "full control: no verb" 64
    if [[ $full == /usr/lib/karchy/* ]]; then
      expect "full control: not as root" 77 grant docker
      expect "full control: an install with a bad id" 64 install 'x;id'
      expect "full control: an install of an unknown id" 65 install no-such-app
      expect "full control: an install, not as root" 77 install docker
    fi
  fi
  helper=${full%-full-control}
fi

# needs: JSON, an object, with only the apps that lack something.
out=$("$helper" needs 2>/dev/null) && jq -e 'type == "object"' <<<"$out" >/dev/null && ok "needs answers with an object" || bad "needs: [$out]"
out=$("$helper" needs docker 2>/dev/null) && jq -e 'type == "object" and (keys - ["docker"] == [])' <<<"$out" >/dev/null &&
  ok "needs for one app names no other" || bad "needs docker: [$out]"
# The environment can't ask for full control without root: the variable
# matters to grant alone, which needs root.
if ((EUID != 0)); then
  code=0
  KARCHY_APP_ACCESS_FULL=1 "$helper" grant docker >/dev/null 2>&1 || code=$?
  ((code == 77)) && ok "the full-control variable gives nothing without root" || bad "full-control variable: exit $code"
fi
# Nor does it make the ordinary install give more: app-packages reads it only
# as root, behind the full-control program.
if ((EUID != 0)) && [[ $helper == /usr/lib/karchy/* ]]; then
  code=0
  KARCHY_APP_ACCESS_FULL=1 /usr/lib/karchy/app-packages install docker >/dev/null 2>&1 || code=$?
  ((code == 77)) && ok "the full-control variable gives an install nothing without root" || bad "full-control variable, install: exit $code"
fi
((fails == 0)) && echo "app-access: all as expected"
exit "$fails"
