#!/bin/bash
# karchy-containers' container states, volumes, CPU and memory, shell and
# remove-volume (D-63, D-261, D-361) against a fake engine on PATH: Podman's
# and Docker's own output shapes in, the one JSON shape the Containers window
# reads out.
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
    elif [[ $3 == gone ]]; then
      echo "Error: no such container gone" >&2
      exit 125
    else cat <<'J'
[{"Id":"21717fd4f92aaaaa","Name":"web","RestartCount":0,"HostConfig":{"RestartPolicy":{"Name":""}},
  "Path":"/docker-entrypoint.sh","Args":["nginx","-g","daemon off;"],"Config":{"Env":["PATH=/usr/bin","EMPTY=","A=b=c"]},
  "State":{"Status":"running","Running":true,"ExitCode":0,"OOMKilled":false,"StartedAt":"2026-12-03T01:00:17.3-05:00","FinishedAt":"0001-01-01T00:00:00Z","Health":{"Status":"unhealthy"}},
  "Mounts":[{"Type":"volume","Name":"webdata","Destination":"/data","RW":true},{"Type":"bind","Source":"/etc/x","Destination":"/x","RW":false}]},
 {"Id":"ce3162d74abfbbbb","Name":"worker","RestartCount":14,"HostConfig":{"RestartPolicy":{"Name":"always"}},
  "State":{"Status":"running","ExitCode":0,"StartedAt":"2026-12-03T06:00:00Z","FinishedAt":"2026-12-03T05:59:57Z"},"Mounts":[]},
 {"Id":"79cfb44b7d12cccc","Name":"old","RestartCount":0,"HostConfig":{"RestartPolicy":{"Name":"no"}},
  "State":{"Status":"exited","ExitCode":137,"OOMKilled":true,"StoppedByUser":false,"StartedAt":"2026-12-03T06:00:00Z","FinishedAt":"2026-12-03T06:05:00Z"},
  "Mounts":[{"Type":"volume","Name":"webdata","Destination":"/data"}]}]
J
    fi ;;
  "ps -a") cat <<'J'
[{"Id":"21717fd4f92aaaaa","Names":["web"],"Image":"docker.io/library/nginx:alpine","State":"running","Status":"Up 3 hours (unhealthy)","Ports":[],"Labels":{},"Created":1764741617},
 {"Id":"ce3162d74abfbbbb","Names":["worker"],"Image":"busybox","State":"running","Status":"Up 3 seconds","Labels":{"com.docker.compose.project":"shop","com.docker.compose.service":"worker"},"Created":1764741617},
 {"Id":"79cfb44b7d12cccc","Names":["old"],"Image":"busybox","State":"exited","Status":"Exited (137) 2 hours ago","Labels":{},"Created":1764741617},
 {"Id":"0000infra0000000","Names":["infra"],"IsInfra":true,"State":"running","Status":"Up","Labels":{},"Created":1}]
J
  ;;
  "system df")
    if [[ $3 == --format ]]; then cat <<'J'
[{"Type":"Images","TotalCount":340,"RawSize":20875461243,"RawReclaimable":20049997774,"Size":"20.88GB","Reclaimable":"20.05GB (96%)"},
 {"Type":"Containers","TotalCount":15,"RawSize":238159,"RawReclaimable":69238},
 {"Type":"Local Volumes","TotalCount":23,"RawSize":50321846413,"RawReclaimable":3929329395}]
J
      exit
    fi
    cat <<'T'
Images space usage:

REPOSITORY                 TAG         IMAGE ID      CREATED     SIZE        SHARED SIZE  UNIQUE SIZE  CONTAINERS
docker.io/library/alpine   latest      3ea06e4cb95e  3 weeks     8.726MB     8.714MB      11.87kB      1

Local Volumes space usage:

VOLUME NAME  LINKS       SIZE
webdata      2           1.393kB
spare        0           0B
T
  ;;
  "images --format") cat <<'J'
[{"Id":"aaaaaaaaaaaaaaaa","Size":6185000,"Created":1764741617,"Containers":0},
 {"Id":"bbbbbbbbbbbbbbbb","Names":["docker.io/library/nginx:alpine","localhost/web:1"],"Size":48200000,"Created":1764741617,"Containers":2}]
J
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

# Each container's state from one inspect: health, restarts and policy, exit
# code, out of memory, start and finish; Podman's pod infra containers left
# out. The bar's summary splits running from stopped.
out=$(podman list)
check "podman list: states" "$(jq -c '[.containers[] | [.name, .health, .restarts, .restartPolicy, .exitCode, .oom, .stoppedByUser]]' <<<"$out")" \
  '[["old","",0,"no",137,true,false],["web","unhealthy",0,"no",0,false,false],["worker","",14,"always",0,false,false]]'
check "podman list: times" "$(jq -c '[.containers[] | [.started, .finished]]' <<<"$out")" \
  "[[$(date -d 2026-12-03T06:00:00Z +%s),$(date -d 2026-12-03T06:05:00Z +%s)],[$(date -d 2026-12-03T06:00:17Z +%s),0],[$(date -d 2026-12-03T06:00:00Z +%s),$(date -d 2026-12-03T05:59:57Z +%s)]]"
check "podman list: one inspect" "$(grep -c '^podman container inspect 21717fd4f92a ce3162d74abf 79cfb44b7d12$' "$log")" 1
out=$(podman summary)
check "podman summary" "$(jq -c '[(.running | map(.name)), (.stopped | map([.name, .exitCode, .oom]))]' <<<"$out")" '[["web","worker"],[["old",137,true]]]'

# A running container's labels are an image's word. They add a Compose
# project that isn't remembered yet, and only with an absolute folder that
# exists and absolute files that exist; they never change a project that is
# remembered.
mkdir -p "$work/hostile" "$work/real/shop" "$work/real/evil"
: >"$work/real/shop/compose.yaml"
: >"$work/real/evil/compose.yaml"
cat >"$work/hostile/podman" <<EOF
#!/bin/bash
if [[ "\$1 \$2" == "ps -a" ]]; then cat "$work/ps.json"; else exec "$work/podman/podman" "\$@"; fi
EOF
chmod +x "$work/hostile/podman"
cp "$work/podman/setsid" "$work/podman/karchy-notification-send" "$work/hostile/"
hostile() { PATH=$work/hostile:$root/bin:/usr/bin:/bin "$cmd" "$@"; }
labels() { # <project> <workdir> <files>
  jq -cn --arg p "$1" --arg w "$2" --arg f "$3" '[{Id: "ce3162d74abfbbbb", Names: ["worker"], Image: "busybox", State: "running", Status: "Up",
    Labels: {"com.docker.compose.project": $p, "com.docker.compose.project.working_dir": $w, "com.docker.compose.project.config_files": $f}, Created: 1}]' >"$work/ps.json"
}
projects=$work/state/karchy/containers/projects.json
rm -f "$projects"
labels shop "$work/real/shop" "$work/real/shop/compose.yaml"
hostile list >/dev/null
check "labels add a new project" "$(jq -c '.shop' "$projects")" "{\"workdir\":\"$work/real/shop\",\"files\":\"$work/real/shop/compose.yaml\"}"
labels shop "$work/real/evil" "$work/real/evil/compose.yaml"
out=$(hostile list)
hostile list >/dev/null
check "labels leave a remembered project alone" "$(jq -c '.shop.files' "$projects")" "\"$work/real/shop/compose.yaml\""
check "labels leave a remembered project alone in the list" "$(jq -c '.projects[0] | [.workdir, .files]' <<<"$out")" "[\"$work/real/shop\",\"$work/real/shop/compose.yaml\"]"
rm -f "$projects"
for case in "relative|rel/dir|rel/c.yaml" "missing|$work/none|$work/none/c.yaml" "file as folder|$work/real/shop/compose.yaml|$work/real/shop/compose.yaml" "folder as file|$work/real/shop|$work/real/shop"; do
  IFS='|' read -r name dir file <<<"$case"
  labels p "$dir" "$file"
  out=$(hostile list)
  check "labels: $name is not used" "$(jq -c '.projects[0] | [.workdir, .files]' <<<"$out"):$(test -e "$projects" && jq -c 'keys' "$projects")" '["",""]:'
done

# Images biggest first, sizes in bytes, every tag; what the disk holds as
# `system df` counts it; several images or volumes removed one by one, each
# said as it goes.
out=$(podman images)
check "podman images" "$(jq -c '[.[] | [.id, .name, .names, .size, .containers]]' <<<"$out")" \
  '[["bbbbbbbbbbbb","docker.io/library/nginx:alpine",["docker.io/library/nginx:alpine","localhost/web:1"],48200000,2],["aaaaaaaaaaaa","<none>",[],6185000,0]]'
check "podman disk" "$(podman disk | jq -c '[.images.size, .images.reclaimable, .volumes.count, .containers.reclaimable]')" '[20875461243,20049997774,23,69238]'
: >"$log"
out=$(podman remove-image docker.io/library/nginx:alpine localhost/web:1)
podman remove-volume spare other >/dev/null
check "remove several" "$(cat "$log")" $'podman rmi docker.io/library/nginx:alpine\npodman rmi localhost/web:1\npodman volume rm spare\npodman volume rm other'
check "remove several: each said" "$(jq -c '[.item, .removed]' <<<"$out" | paste -sd' ')" '["docker.io/library/nginx:alpine",true] ["localhost/web:1",true]'

# Details of one container: its command as a shell takes it, restart
# policy, mounts, environment; an unknown one fails with the engine's words.
out=$(podman details web)
check "details" "$(jq -c '[.command, .restartPolicy, .mounts[0], .mounts[1].readOnly, .env]' <<<"$out")" \
  '["/docker-entrypoint.sh nginx -g '"'daemon off;'"'","no",{"type":"volume","name":"webdata","source":"","destination":"/data","readOnly":false},true,[{"name":"PATH","value":"/usr/bin"},{"name":"EMPTY","value":""},{"name":"A","value":"b=c"}]]'
err=$(podman details gone 2>&1 >/dev/null); code=$?
check "details: unknown" "$code:$err" "1:Error: no such container gone"

# Logs: the last lines, or those and then each new one (the engine's own
# follow, which the window reads as a stream).
: >"$log"
podman logs web 50 >/dev/null
podman logs web 300 --follow >/dev/null
podman logs web --follow >/dev/null
check "logs, then follow" "$(cat "$log")" $'podman logs --tail 50 web\npodman logs --follow --tail 300 web\npodman logs --follow --tail 300 web'
podman logs web --follow 20 >/dev/null 2>&1
check "logs: --follow takes no number after it" "$?" 2
podman logs web 300 --tail >/dev/null 2>&1
check "logs: an unknown option" "$?" 2

# A paused container resumes with the engine's own unpause.
: >"$log"
podman unpause web >/dev/null
check "unpause" "$(grep -c '^podman unpause web$' "$log")" 1

# Volumes: who uses each (stopped containers too), its size, its age.
out=$(podman volumes)
check "podman volumes: names" "$(jq -c 'map(.name)' <<<"$out")" '["0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef","spare","webdata"]'
check "podman volumes: users" "$(jq -c '.[] | select(.name == "webdata") | .containers' <<<"$out")" '["old","web"]'
check "podman volumes: unused" "$(jq -c '.[] | select(.name == "spare") | .containers' <<<"$out")" '[]'
check "podman volumes: size in bytes" "$(jq -c '[.[] | .size]' <<<"$out")" '[null,0,1393]'
check "podman volumes: created" "$(jq '.[] | select(.name == "webdata") | .created' <<<"$out")" "$(date -d 2026-12-03T06:00:17Z +%s)"
check "podman volumes: created in UTC" "$(jq '.[] | select(.name == "spare") | .created' <<<"$out")" "$(date -d 2026-12-03T06:00:00Z +%s)"

# Remove a volume: done, or the engine's reason and exit 1.
check "remove-volume" "$(podman remove-volume spare)" '{"item":"spare","removed":true,"error":""}'
err=$(podman remove-volume webdata 2>&1 >/dev/null); code=$?
check "remove-volume in use fails" "$code" 1
check "remove-volume says why" "$err" "Error: volume webdata is being used by the following container(s): 21717fd4f92a"
# One in use doesn't keep the rest: each is said, the one that stayed with
# the engine's reason, and one notification.
: >"$log"
out=$(podman remove-volume webdata spare 2>/dev/null); code=$?
check "remove-volume: one in use" "$code:$(jq -c '[.item, .removed, .error]' <<<"$out" | paste -sd' ')" \
  '1:["webdata",false,"Error: volume webdata is being used by the following container(s): 21717fd4f92a"] ["spare",true,""]'
check "remove-volume: one notification" "$(grep -c 'karchy-notification-send' "$log")" 1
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
  "container inspect") echo '[{"Id":"abc000000000","Name":"/db","Image":"sha256:1111111111110000","Mounts":[{"Type":"volume","Name":"pgdata"}]}]' ;;
  "system df")
    if [[ $3 == -v ]]; then echo '[{"Name":"pgdata","Links":"1","Size":"38.5MB"}]'
    else
      echo '{"Type":"Images","TotalCount":"3","Active":"1","Size":"1.2GB","Reclaimable":"400MB (33%)"}'
      echo '{"Type":"Local Volumes","TotalCount":"1","Active":"1","Size":"38.5MB","Reclaimable":"0B (0%)"}'
    fi ;;
  "images --no-trunc")
    echo '{"ID":"sha256:1111111111110000","Repository":"postgres","Tag":"16","Size":"438MB","CreatedAt":"2026-11-01 10:00:00 +0000 UTC","Containers":"N/A"}'
    echo '{"ID":"sha256:1111111111110000","Repository":"localhost/db","Tag":"latest","Size":"438MB","CreatedAt":"2026-11-01 10:00:00 +0000 UTC","Containers":"N/A"}'
    echo '{"ID":"sha256:2222222222220000","Repository":"<none>","Tag":"<none>","Size":"1.5GB","CreatedAt":"2026-11-02 10:00:00 +0000 UTC","Containers":"N/A"}' ;;
  "stats --format") printf '\033[2J\033[Habc123456789\tdb\t2.50%%\t1.5MiB / 7.6GiB\n' ;;
esac
FAKE
} >"$work/docker/docker"
chmod +x "$work/docker/docker"
docker() { PATH=$work/docker:$work/tools "$cmd" "$@"; }
check "docker is the engine" "$(docker engine)" docker
out=$(docker volumes)
check "docker volumes" "$(jq -c '.[0] | [.name, .size, .containers, .created]' <<<"$out")" "[\"pgdata\",38500000,[\"db\"],$(date -d 2026-12-01T09:00:00Z +%s)]"
check "docker images: tags together, containers counted" "$(docker images | jq -c '[.[] | [.id, .name, .names, .size, .containers]]')" \
  '[["222222222222","<none>",[],1500000000,0],["111111111111","postgres:16",["postgres:16","localhost/db:latest"],438000000,1]]'
check "docker disk" "$(docker disk | jq -c '[.images.count, .images.size, .images.reclaimable, .volumes.size]')" '[3,1200000000,400000000,38500000]'
check "docker stats: escape dropped, binary units" "$(docker stats)" '{"id":"abc123456789","name":"db","cpu":2.5,"memory":1572864,"limit":8160437862}'

exit $fails
