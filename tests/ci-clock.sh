#!/bin/bash
# The CI clock (tools/ci-clock, D-225) against a stand-in for GitHub's API:
# when each schedule is due, a dispatch with its inputs, retries that wait and
# ones that don't, the healthcheck, the daily catch-up after a restart, and
# that the token is never in the log or on a command line.
# Usage: tests/ci-clock.sh [repo root] [--container]
#   --container  also start compose.yaml with podman-compose or docker compose
#                (without one, its entrypoint with podman or docker run)
set -uo pipefail
root=$(realpath "${1:-.}")
container=false
[[ ${2:-} == "--container" || ${1:-} == "--container" ]] && container=true
[[ ${1:-} == "--container" ]] && root=$(realpath .)
clock=$root/tools/ci-clock/ci-clock
tmp=$(mktemp -d)
pids=()
trap 'kill "${pids[@]}" 2>/dev/null; rm -rf "$tmp"' EXIT
pass=0 failures=0
# A log without its timestamps.
# shellcheck disable=SC2001
strip() { sed 's/^[^ ]* //' <<<"$1"; }
check() { if [[ $2 == "$3" ]]; then pass=$((pass + 1)); else failures=$((failures + 1)); echo "FAIL: $1: got [$2] want [$3]"; fi; }

# --- compose.yaml is made from ci-clock and schedule ---------------------------
"$root/tools/ci-clock/make-compose" "$tmp/compose.yaml"
cmp -s "$tmp/compose.yaml" "$root/tools/ci-clock/compose.yaml"
check "compose.yaml is up to date (run tools/ci-clock/make-compose)" $? 0

# --- When each schedule is due ---------------------------------------------
t=$(date -u -d 2026-12-01T10:07:30Z +%s)
at() { date -u -d "@$1" +%FT%TZ; }
check "every 15m" "$(at "$("$clock" next "every 15m" "$t")")" 2026-12-01T10:15:00Z
check "every 15m on the mark" "$(at "$("$clock" next "every 15m" "$(date -u -d 2026-12-01T10:15:00Z +%s)")")" 2026-12-01T10:30:00Z
check "every 2h" "$(at "$("$clock" next "every 2h" "$t")")" 2026-12-01T12:00:00Z
check "daily, later today" "$(at "$("$clock" next "daily 18:05" "$t")")" 2026-12-01T18:05:00Z
check "daily, passed today" "$(at "$("$clock" next "daily 06:17" "$t")")" 2026-12-02T06:17:00Z
"$clock" next "daily 25:00" "$t" >/dev/null 2>&1
check "an hour that doesn't exist" $? 1
"$clock" next "weekly 06:00" "$t" >/dev/null 2>&1
check "an unknown schedule" $? 1

# --- A stand-in for GitHub's API ----------------------------------------------
# $tmp/api/answers: status codes to give dispatches, one per line, in order
# (204 once they run out). $tmp/api/workflows: the workflows that exist.
# Every request is written to $tmp/api/requests as
# "METHOD PATH AUTHORIZATION BODY".
mkdir -p "$tmp/api"
printf '%s\n' hyprland.yml release.yml upkeep.yml >"$tmp/api/workflows"
cat >"$tmp/api/server.py" <<'PY'
import http.server, json, os, sys
d = sys.argv[1]
class H(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def answer(self, code, body=None):
        data = json.dumps(body).encode() if body is not None else b""
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)
    def record(self, body=""):
        with open(os.path.join(d, "requests"), "a") as f:
            f.write(f"{self.command} {self.path} {self.headers.get('Authorization', '-')} {body}\n")
    def do_GET(self):
        self.record()
        workflows = open(os.path.join(d, "workflows")).read().split()
        name = self.path.rsplit("/", 1)[-1]
        if self.path.startswith("/repos/test/repo/actions/workflows/") and name in workflows:
            self.answer(200, {"path": f".github/workflows/{name}", "state": "active"})
        else:
            self.answer(404, {"message": "Not Found"})
    def do_POST(self):
        n = int(self.headers.get("Content-Length", 0))
        body = self.rfile.read(n).decode()
        self.record(body)
        path = os.path.join(d, "answers")
        answers = open(path).read().split() if os.path.exists(path) else []
        code = int(answers.pop(0)) if answers else 204
        open(path, "w").write("\n".join(answers))
        if code == 204:
            self.answer(204)
        else:
            self.answer(code, {"message": {401: "Bad credentials", 422: "Unexpected inputs provided"}.get(code, "Server Error")})
s = http.server.ThreadingHTTPServer(("127.0.0.1", 0), H)
open(os.path.join(d, "port"), "w").write(str(s.server_address[1]))
s.serve_forever()
PY
python3 "$tmp/api/server.py" "$tmp/api" &
pids+=($!)
for _ in {1..50}; do [[ -s $tmp/api/port ]] && break; sleep 0.1; done
port=$(<"$tmp/api/port")

token=github_pat_TESTTOKEN0123456789
export GITHUB_API_URL=http://127.0.0.1:$port CI_CLOCK_REPO=test/repo CI_CLOCK_BACKOFF=1 CI_CLOCK_ATTEMPTS=3
export CI_CLOCK_STATE=$tmp/state GITHUB_TOKEN=$token
answers() { printf '%s\n' "$@" >"$tmp/api/answers"; }
requests() { grep -c "^$1 " "$tmp/api/requests" 2>/dev/null || echo 0; }
reset() { : >"$tmp/api/requests"; rm -f "$tmp/api/answers"; }

# --- One dispatch -------------------------------------------------------------
reset
out=$("$clock" dispatch release.yml main '{"daily": "true"}')
check "dispatch: exit" $? 0
check "dispatch: one line" "$(strip "$out")" "dispatched release.yml on main"
check "dispatch: request" "$(cut -d' ' -f1,2,3,4 "$tmp/api/requests")" \
  "POST /repos/test/repo/actions/workflows/release.yml/dispatches Bearer $token"
check "dispatch: body" "$(cut -d' ' -f5- "$tmp/api/requests" | jq -c .)" '{"ref":"main","inputs":{"daily":"true"}}'
check "dispatch: no heartbeat" "$("$clock" health 2>&1; echo $?)" $'the clock has stopped ticking\n1'
date +%s >"$tmp/state/heartbeat"
check "dispatch: healthy with a heartbeat" "$("$clock" health; echo $?)" $'ok\n0'

# A server error is tried again, and the clock stays healthy when it passes.
reset
answers 502 500
out=$("$clock" dispatch hyprland.yml main)
check "retry: exit" $? 0
check "retry: requests" "$(requests POST)" 3
check "retry: log" "$(strip "$out")" $'retrying hyprland.yml in 1s: HTTP 502: Server Error\nretrying hyprland.yml in 2s: HTTP 500: Server Error\ndispatched hyprland.yml on main (attempt 3)'

# Failing every attempt makes the clock unhealthy until a dispatch works.
reset
answers 500 500 500
out=$("$clock" dispatch hyprland.yml main)
check "gives up: exit" $? 1
check "gives up: requests" "$(requests POST)" 3
check "gives up: log" "$(tail -n1 <<<"$out" | sed 's/^[^ ]* //')" "failed hyprland.yml on main after 3 attempt(s): HTTP 500: Server Error"
check "gives up: unhealthy" "$("$clock" health; echo $?)" $'hyprland: HTTP 500: Server Error\n1'
"$clock" dispatch hyprland.yml main >/dev/null
check "recovers: healthy" "$("$clock" health; echo $?)" $'ok\n0'

# A bad token isn't tried again.
reset
answers 401
out=$("$clock" dispatch upkeep.yml main)
check "401: exit" $? 1
check "401: one request" "$(requests POST)" 1
check "401: log" "$(strip "$out")" "failed upkeep.yml on main after 1 attempt(s): HTTP 401: Bad credentials (the token is wrong, expired or revoked)"
check "401: unhealthy" "$("$clock" health >/dev/null; echo $?)" 1
"$clock" dispatch upkeep.yml main >/dev/null

# GitHub can't be reached: retried, then reported.
reset
out=$(GITHUB_API_URL=http://127.0.0.1:1 "$clock" dispatch upkeep.yml main)
check "unreachable: exit" $? 1
check "unreachable: retried" "$(grep -c retrying <<<"$out")" 2
"$clock" dispatch upkeep.yml main >/dev/null

# Inputs that aren't JSON, and a token that isn't one.
out=$("$clock" dispatch upkeep.yml main '{daily}')
check "bad inputs" "$?/$(strip "$out")" "1/failed upkeep.yml: its inputs aren't a JSON object: {daily}"
"$clock" dispatch upkeep.yml main >/dev/null
out=$(GITHUB_TOKEN='abc"def' "$clock" dispatch upkeep.yml main)
check "bad token" "$?/$(strip "$out")" "1/the token has characters a GitHub token doesn't; copy it again"
out=$(env -u GITHUB_TOKEN GITHUB_TOKEN_FILE="$tmp/none" "$clock" dispatch upkeep.yml main)
check "no token" "$?/$(strip "$out")" "1/no token: set GITHUB_TOKEN, or give it as the Docker secret github_token"
printf '%s\n' "$token" >"$tmp/token"
reset
env -u GITHUB_TOKEN GITHUB_TOKEN_FILE="$tmp/token" "$clock" dispatch upkeep.yml main >/dev/null
check "token from a file" "$(cut -d' ' -f4 "$tmp/api/requests")" "$token"

# --- The clock ----------------------------------------------------------------
reset
cat >"$tmp/schedule" <<'EOF'
# a comment
every 2s   hyprland.yml main
daily 00:00 release.yml main {"daily": "true"}   # not due in this test
every 1h   promote.yml main
EOF
rm -rf "$tmp/state"
CI_CLOCK_SCHEDULE=$tmp/schedule "$clock" run >"$tmp/log" 2>&1 &
pid=$!
pids+=("$pid")
sleep 5.5
# The token is on no command line while it runs (grep reads it from a file,
# so that its own isn't one).
check "token: not in argv" "$(grep -laFf "$tmp/token" /proc/[0-9]*/cmdline 2>/dev/null | wc -l)" 0
health=$("$clock" health)
kill "$pid"
wait "$pid" 2>/dev/null
log=$(sed 's/^[^ ]* //' "$tmp/log")
check "run: started" "$(head -n1 <<<"$log" | cut -c1-40)" "can't see promote.yml in test/repo: HTTP"
check "run: start line" "$(grep -c '^started: 3 workflow(s) of test/repo' <<<"$log")" 1
dispatches=$(grep -c '^dispatched hyprland.yml on main$' <<<"$log")
[[ $dispatches == [23] ]] && dispatches=ok
check "run: every 2s for 5.5s" "$dispatches" ok
check "run: nothing else dispatched" "$(grep -c '^dispatched' <<<"$log")" "$(grep -c '^dispatched hyprland' <<<"$log")"
check "run: a missing workflow is unhealthy" "$health" "promote: HTTP 404: Not Found"
check "run: stops on TERM" "$(tail -n1 <<<"$log")" "stopped"
check "token: not in the log" "$(grep -c "TESTTOKEN" "$tmp/log")" 0

# A daily run missed while the clock was down is started when it comes back,
# if it was due earlier today; one that ran today isn't.
now=$(date -u +%s)
slot=$(date -u -d "@$((now - 60))" +%H:%M)
[[ $slot == 23:59 ]] && slot=00:00 # just after midnight: nothing missed today
printf 'daily %s upkeep.yml main\ndaily %s release.yml main\n' "$slot" "$slot" >"$tmp/schedule"
echo $((now - 86400)) >"$tmp/state/last/upkeep"
echo "$now" >"$tmp/state/last/release"
reset
CI_CLOCK_SCHEDULE=$tmp/schedule "$clock" run >"$tmp/log" 2>&1 &
pid=$!
pids+=("$pid")
sleep 1.5
kill "$pid"
wait "$pid" 2>/dev/null
log=$(sed 's/^[^ ]* //' "$tmp/log")
if [[ $slot != 00:00 ]]; then
  check "catch-up: missed today" "$(grep -c '^dispatched upkeep.yml on main$' <<<"$log")" 1
  check "catch-up: says so" "$(grep -c "^catching up: upkeep.yml was due at $slot" <<<"$log")" 1
  check "catch-up: ran today" "$(grep -c '^dispatched release.yml' <<<"$log")" 0
fi

# A schedule line it can't read stops it at once.
printf 'hourly hyprland.yml main\n' >"$tmp/schedule"
out=$(CI_CLOCK_SCHEDULE=$tmp/schedule timeout 5 "$clock" run)
check "bad schedule" "$?/$(strip "$out")" "1/schedule: can't read the line: hourly hyprland.yml main"

# --- The container ------------------------------------------------------------
# compose.yaml as Portainer gets it, started with a compose tool (podman-compose,
# docker compose or docker-compose) against the stand-in, with an override
# that points it there and checks its health every 2 s. Without a compose tool,
# the same image, entrypoint and environment with a plain `podman run`.
if [[ $container == true ]]; then
  reset
  name=ci-clock-test-$$
  dir=$root/tools/ci-clock
  compose=() engine=""
  if command -v podman-compose >/dev/null; then
    compose=(podman-compose) engine=podman
  elif command -v docker >/dev/null && docker compose version >/dev/null 2>&1; then
    compose=(docker compose) engine=docker
  elif command -v docker-compose >/dev/null && command -v docker >/dev/null; then
    compose=(docker-compose) engine=docker
  else
    engine=$(command -v podman || command -v docker)
  fi
  if ((${#compose[@]} > 0)); then
    cat >"$tmp/override.yaml" <<EOF
services:
  ci-clock:
    container_name: $name
    network_mode: host
    environment:
      GITHUB_API_URL: $GITHUB_API_URL
      CI_CLOCK_REPO: $CI_CLOCK_REPO
    healthcheck:
      interval: 2s
EOF
    project=(-p "$name" -f "$dir/compose.yaml" -f "$tmp/override.yaml")
    echo "ci-clock: starting compose.yaml with ${compose[*]}"
    trap '"${compose[@]}" "${project[@]}" down -v >/dev/null 2>&1; kill "${pids[@]}" 2>/dev/null; rm -rf "$tmp"' EXIT
    "${compose[@]}" "${project[@]}" up -d >"$tmp/compose.log" 2>&1
    check "container: compose up" $? 0
  else
    image=$(sed -n 's/^    image: //p' "$dir/compose.yaml")
    echo "ci-clock: no compose tool; starting compose.yaml's image and entrypoint with $engine run"
    trap '"$engine" rm -f -v "$name" >/dev/null 2>&1; kill "${pids[@]}" 2>/dev/null; rm -rf "$tmp"' EXIT
    "$engine" run -d --name "$name" --network host --init \
      -e GITHUB_API_URL -e CI_CLOCK_REPO -e GITHUB_TOKEN \
      -e CI_CLOCK_SCHEDULE_TEXT="$(<"$dir/schedule")" -e CI_CLOCK_SCRIPT="$(<"$dir/ci-clock")" \
      -v /var/lib/ci-clock --health-cmd '/usr/local/bin/ci-clock health' --health-interval 2s \
      --entrypoint /bin/sh "$image" -c "$("$dir/make-compose" --entrypoint)" >/dev/null
    check "container: run" $? 0
  fi
  # The first start installs bash, curl and jq.
  for _ in {1..120}; do
    "$engine" logs "$name" 2>&1 | grep -q 'started:' && break
    sleep 1
  done
  check "container: started" "$("$engine" logs "$name" 2>&1 | grep -c 'started: 4 workflow(s) of test/repo')" 1
  check "container: checked each workflow" "$(requests GET)" 4
  check "container: unhealthy while promote.yml is missing" "$("$engine" exec "$name" ci-clock health)" "promote: HTTP 404: Not Found"
  out=$("$engine" exec "$name" ci-clock dispatch promote.yml)
  check "container: dispatched" "$(requests POST)/$(strip "$out")" "1/dispatched promote.yml on main"
  status=""
  for _ in {1..30}; do
    status=$("$engine" inspect "$name" --format '{{.State.Health.Status}}' 2>/dev/null)
    [[ $status == healthy ]] && break
    sleep 1
  done
  check "container: healthy" "$status" healthy
  check "container: token not in the log" "$("$engine" logs "$name" 2>&1 | grep -c TESTTOKEN)" 0
fi

echo "ci-clock: $pass passed, $failures failed"
((failures == 0))
