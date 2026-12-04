#!/bin/bash
# karchy-containers' volumes, CPU and memory, shell and remove-volume (D-63,
# D-261) against a fake engine on PATH: Podman's and Docker's own output
# shapes in, the one JSON shape the Containers window reads out.
# Usage: tests/containers-command.sh [checkout]
root=${1:-$(cd "$(dirname "$0")/.." && pwd)}
cmd=$root/bin/karchy-containers
fails=0
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export HOME=$work/home XDG_STATE_HOME=$work/state
mkdir -p "$HOME" "$work/podman" "$work/docker"
log=$work/calls

check() {
  if [[ $2 == "$3" ]]; then echo "ok   $1"; else echo "FAIL $1: got [$2] want [$3]"; fails=1; fi
}

# The terminal: what karchy would open, written down instead.
for tool in setsid karchy-notification-send; do
  printf '#!/bin/bash\necho "%s $*" >>"%s"\n' "$tool" "$log" >"$work/podman/$tool"
  chmod +x "$work/podman/$tool"
  cp "$work/podman/$tool" "$work/docker/$tool"
done

# Podman: web (running, mounts webdata), worker (running, no shell but sh),
# pause (running, no shell at all), old (stopped). Volumes webdata and spare.
cat >"$work/podman/podman" <<'FAKE'
#!/bin/bash
echo "podman $*" >>"$CALLS"
case "$1 $2" in
  "volume ls") cat <<'J'
[{"Name":"webdata","Driver":"local","CreatedAt":"2026-12-03T01:00:17.307998997-05:00"},
 {"Name":"spare","Driver":"local","CreatedAt":"2026-12-03T06:00:00Z"},
 {"Name":"0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef","Driver":"local","CreatedAt":"2026-12-03T06:00:00Z"}]
J
  ;;
  "volume rm") [[ $3 == webdata ]] && { echo "Error: volume webdata is being used by the following container(s): 21717fd4f92a" >&2; exit 2; }; echo "$3" ;;
  "ps -aq") printf '%s\n' 21717fd4f92a ce3162d74abf 79cfb44b7d12 ;;
  "container inspect")
    if [[ $3 == --format ]]; then
      case $5 in web | worker | pause) echo true ;; old) echo false ;; *) echo "Error: no such container $5" >&2; exit 125 ;; esac
    else cat <<'J'
[{"Name":"web","Mounts":[{"Type":"volume","Name":"webdata","Destination":"/data"},{"Type":"bind","Source":"/etc/x","Destination":"/x"}]},
 {"Name":"worker","Mounts":[]},
 {"Name":"old","Mounts":[{"Type":"volume","Name":"webdata","Destination":"/data"}]}]
J
    fi ;;
  "system df") cat <<'T'
Images space usage:

REPOSITORY                 TAG         IMAGE ID      CREATED     SIZE        SHARED SIZE  UNIQUE SIZE  CONTAINERS
docker.io/library/alpine   latest      3ea06e4cb95e  3 weeks     8.726MB     8.714MB      11.87kB      1

Local Volumes space usage:

VOLUME NAME  LINKS       SIZE
webdata      2           1.393kB
spare        0           0B
T
  ;;
  "stats --format")
    printf '21717fd4f92a\tweb\t0.22%%\t6.185MB / 4.088GB\n'
    printf 'ce3162d74abf\tworker\t101.50%%\t237.6kB / 4.088GB\n'
    printf 'not a reading\n' ;;
  "exec web") [[ $3 == bash || $3 == sh ]] ;;
  "exec worker") [[ $3 == sh ]] ;;
  "exec pause") exit 127 ;;
  *) exit 0 ;;
esac
FAKE
chmod +x "$work/podman/podman"
export CALLS=$log

podman() { PATH=$work/podman:$root/bin:/usr/bin:/bin "$cmd" "$@"; }

# Volumes: who uses each (stopped containers too), its size, its age.
out=$(podman volumes)
check "podman volumes: names" "$(jq -c 'map(.name)' <<<"$out")" '["0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef","spare","webdata"]'
check "podman volumes: users" "$(jq -c '.[] | select(.name == "webdata") | .containers' <<<"$out")" '["old","web"]'
check "podman volumes: unused" "$(jq -c '.[] | select(.name == "spare") | .containers' <<<"$out")" '[]'
check "podman volumes: size in bytes" "$(jq -c '[.[] | .size]' <<<"$out")" '[null,0,1393]'
check "podman volumes: created" "$(jq '.[] | select(.name == "webdata") | .created' <<<"$out")" "$(date -d 2026-12-03T06:00:17Z +%s)"
check "podman volumes: created in UTC" "$(jq '.[] | select(.name == "spare") | .created' <<<"$out")" "$(date -d 2026-12-03T06:00:00Z +%s)"

# Remove a volume: done, or the engine's reason and exit 1.
check "remove-volume" "$(podman remove-volume spare)" "spare"
err=$(podman remove-volume webdata 2>&1 >/dev/null); code=$?
check "remove-volume in use fails" "$code" 1
check "remove-volume says why" "$err" "Error: volume webdata is being used by the following container(s): 21717fd4f92a"
check "remove-volume failure notifies" "$(grep -c 'karchy-notification-send.*Containers: volume rm failed' "$log")" 1

# CPU and memory: one JSON line per reading, CPU as a share of one core,
# memory and its limit in bytes; other lines are dropped.
out=$(podman stats)
check "podman stats: lines" "$(wc -l <<<"$out")" 2
check "podman stats: web" "$(sed -n 1p <<<"$out")" '{"id":"21717fd4f92a","name":"web","cpu":0.22,"memory":6185000,"limit":4088000000}'
check "podman stats: past one core" "$(sed -n 2p <<<"$out" | jq -c '[.cpu, .memory]')" '[101.5,237600]'
check "podman stats: streams" "$(grep -c '^podman stats --format .* --interval 2$' "$log")" 1
grep -q -- '--no-stream' "$log" && { echo "FAIL stats asked for one reading"; fails=1; }

# A shell: bash where there is bash, else sh; none says so and opens nothing.
: >"$log"
podman shell web >/dev/null 2>&1
check "shell: bash" "$(grep -o 'setsid .*' "$log")" "setsid -f uwsm-app -- xdg-terminal-exec --app-id=org.karchy.terminal --title=Shell: web -e podman exec -it web bash"
: >"$log"
podman shell worker >/dev/null 2>&1
check "shell: sh without bash" "$(grep -o 'exec -it worker [a-z]*$' "$log")" "exec -it worker sh"
: >"$log"
err=$(podman shell pause 2>&1); code=$?
check "shell: none, exit 5" "$code" 5
check "shell: none says so" "$err" "pause has no shell: its image has neither bash nor sh."
check "shell: none opens nothing" "$(grep -c setsid "$log")" 0
err=$(podman shell old 2>&1); code=$?
check "shell: stopped" "$code:$err" "1:old isn't running. Start it first."
err=$(podman shell gone 2>&1); code=$?
check "shell: unknown" "$code:$err" "1:Error: no such container gone"

# Docker's shapes. Docker is told apart from podman-docker's `docker` by not
# being a "#!" script: the stand-in has no "#!" line, and bash runs it all
# the same. Only the tools the command needs are on PATH, so a
# real Podman on this machine isn't found.
mkdir -p "$work/tools"
for tool in jq sed awk head tail base64 mkdir mv cat date; do
  ln -s "$(command -v "$tool")" "$work/tools/$tool"
done
{
  printf ': \x7f\n'
  cat <<'FAKE'
case "$1 $2" in
  "volume ls") echo '{"Name":"pgdata","Driver":"local","CreatedAt":"2026-12-01T10:00:00+01:00"}' ;;
  "ps -aq") echo abc ;;
  "container inspect") echo '[{"Name":"/db","Mounts":[{"Type":"volume","Name":"pgdata"}]}]' ;;
  "system df") echo '[{"Name":"pgdata","Links":"1","Size":"38.5MB"}]' ;;
  "stats --format") printf '\033[2J\033[Habc123456789\tdb\t2.50%%\t1.5MiB / 7.6GiB\n' ;;
esac
FAKE
} >"$work/docker/docker"
chmod +x "$work/docker/docker"
docker() { PATH=$work/docker:$work/tools "$cmd" "$@"; }
check "docker is the engine" "$(docker engine)" docker
out=$(docker volumes)
check "docker volumes" "$(jq -c '.[0] | [.name, .size, .containers, .created]' <<<"$out")" "[\"pgdata\",38500000,[\"db\"],$(date -d 2026-12-01T09:00:00Z +%s)]"
check "docker stats: escape dropped, binary units" "$(docker stats)" '{"id":"abc123456789","name":"db","cpu":2.5,"memory":1572864,"limit":8160437862}'

exit $fails
