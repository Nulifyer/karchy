// The Containers window's states, figures and volumes (D-63, D-261, D-361):
// shell/plugins/containers/Model.js against what `karchy-containers stats`
// and `karchy-containers volumes` print.
//
//   bun tests/containers-model.js "$PWD"      (or node)
const assert = require("assert")
const fs = require("fs")
const root = process.argv[2] || "."
// A QML library (.pragma): load its functions without that line.
const src = fs.readFileSync(root + "/shell/plugins/containers/Model.js", "utf8").replace(/^\.(pragma|import).*$/gm, "")
// Its words come through Words.js, which answers English here.
const Words = require("./lib/qml-js.js").load(root + "/shell/Commons/Words.js")
// Every function it declares, by name.
const names = [...src.matchAll(/^function (\w+)/gm)].map((m) => m[1])
const M = new Function("Words", src + "\nreturn { containerMenu: containerMenu, projectMenu: projectMenu, storedMenu: storedMenu, " + names.map((n) => n + ": " + n).join(", ") + " }")(Words)

// States, at a fixed clock: what the engine says (STATE in the command's
// header) decides the words, the color and the icon.
const now = Date.UTC(2026, 11, 13, 12, 0, 0)
const t = now / 1000
const base = { id: "a", name: "a", image: "x", ports: [], health: "", restarts: 0, restarting: false, restartPolicy: "no",
  exitCode: 0, oom: false, stoppedByUser: false, started: t - 3600, finished: 0 }
const c = (o) => Object.assign({}, base, o)
const say = (x) => [M.problem(x, now), M.statusWords(x, false, now), M.statusWords(x, true, now), M.statusRole(x, now), M.stateIcon(x, now)]
assert.deepStrictEqual(say(c({ state: "running", status: "Up 3 hours (healthy)", health: "healthy" })),
  ["", "Running for 3 hours", "Running", "success", "media.play"])
assert.deepStrictEqual(say(c({ state: "running", status: "Up 48 minutes (unhealthy)", health: "unhealthy" })),
  ["unhealthy", "Unhealthy, running for 48 minutes", "Unhealthy", "warning", "ui.warning"])
// A restart loop: the policy started it again moments ago, whether it is
// caught running or in the pause between two runs.
assert.deepStrictEqual(say(c({ state: "running", status: "Up 2 seconds", restarts: 14, restartPolicy: "always", started: t - 2 })),
  ["restarting", "Restarting, 14 times so far", "Restarting", "warning", "ui.warning"])
assert.strictEqual(M.problem(c({ state: "exited", status: "Exited (2) 1 second ago", exitCode: 2, restarts: 14, restartPolicy: "always", finished: t - 1 }), now), "restarting")
assert.strictEqual(M.statusWords(c({ state: "restarting", status: "Restarting (1) 3 seconds ago", restarting: true }), false, now), "Restarting")
// One restart long ago, up since: running.
assert.strictEqual(M.problem(c({ state: "running", status: "Up 2 hours", restarts: 1, restartPolicy: "always", started: t - 7200 }), now), "")
// Stopped by a person: stopped, even when the stop ended in 137.
assert.deepStrictEqual(say(c({ state: "exited", status: "Exited (137) 2 hours ago", exitCode: 137, stoppedByUser: true, finished: t - 7200 })),
  ["", "Stopped 2 hours ago", "Stopped", "", "media.stop"])
assert.deepStrictEqual(say(c({ state: "exited", status: "Exited (0) 2 minutes ago", finished: t - 120 })),
  ["", "Stopped 2 minutes ago", "Stopped", "", "media.stop"])
// 137 nobody asked for: killed, with its code; out of memory says so.
assert.deepStrictEqual(say(c({ state: "exited", status: "Exited (137) 2 minutes ago", exitCode: 137, finished: t - 120 })),
  ["killed", "Killed 2 minutes ago (exit code 137)", "Killed", "error", "ui.error"])
assert.deepStrictEqual(say(c({ state: "exited", status: "Exited (137) 2 minutes ago", exitCode: 137, oom: true, finished: t - 120 })),
  ["oom", "Ran out of memory 2 minutes ago", "Out of memory", "error", "ui.error"])
assert.deepStrictEqual(say(c({ state: "exited", status: "Exited (1) 5 minutes ago", exitCode: 1, finished: t - 300 })),
  ["failed", "Failed 5 minutes ago (exit code 1)", "Failed", "error", "ui.error"])
// With no finish time, when it stopped comes from the status.
assert.strictEqual(M.statusWords(c({ state: "exited", status: "Exited (1) 5 weeks ago", exitCode: undefined, finished: 0 }), false, now), "Failed 5 weeks ago (exit code 1)")
assert.deepStrictEqual(say(c({ state: "paused", status: "Paused" })), ["", "Paused", "Paused", "warning", "media.pause"])
assert.deepStrictEqual(say(c({ state: "created", status: "Created", started: 0 })), ["", "Created, never started", "Created, never started", "", "state.created"])
// The run switch: a paused container resumes; the engine won't start it.
assert.strictEqual(M.switchAction(c({ state: "paused" })), "unpause")
assert.strictEqual(M.switchAction(c({ state: "running" })), "stop")
assert.strictEqual(M.switchAction(c({ state: "exited" })), "start")
assert.strictEqual(M.busyLabel(["unpause", "a"]), "Resuming…")
// A state alone gives its icon.
assert.strictEqual(M.stateIcon("running"), "media.play")

// Sizes in powers of 1000, as the images' are; one decimal below 10.
assert.strictEqual(M.bytesText(0), "0 B")
assert.strictEqual(M.bytesText(999), "999 B")
assert.strictEqual(M.bytesText(1393), "1.4 kB")
assert.strictEqual(M.bytesText(6185000), "6.2 MB")
assert.strictEqual(M.bytesText(48200000), "48 MB")
assert.strictEqual(M.bytesText(1572864), "1.6 MB")
assert.strictEqual(M.bytesText(4088000000), "4.1 GB")
assert.strictEqual(M.bytesText(null), "")
assert.strictEqual(M.bytesText(undefined), "")

// A reading: the id and the two figures; anything else is not one.
assert.deepStrictEqual(M.parseStats('{"id":"21717fd4f92a","name":"web","cpu":0.22,"memory":6185000,"limit":4088000000}'),
  { id: "21717fd4f92a", cpu: 0.22, memory: 6185000 })
assert.strictEqual(M.parseStats("not json"), null)
assert.strictEqual(M.parseStats('{"cpu":1}'), null)
assert.strictEqual(M.parseStats(""), null)

// CPU with one decimal; past 100% when a container uses more than one core.
assert.strictEqual(M.cpuText(0), "0.0%")
assert.strictEqual(M.cpuText(0.04), "0.0%")
assert.strictEqual(M.cpuText(12.345), "12.3%")
assert.strictEqual(M.cpuText(101.5), "101.5%")

// Volumes: an anonymous one by its first 12 digits, as an ID; who uses it.
assert.strictEqual(M.volumeName("webdata"), "webdata")
assert.strictEqual(M.volumeName("0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"), "0123456789ab")
assert.strictEqual(M.volumeUse({ name: "spare", size: 0, containers: [] }), "Unused")
assert.strictEqual(M.volumeUse({ name: "webdata", size: 1393, containers: ["web"] }), "Used by web")
assert.strictEqual(M.volumeUse({ name: "x", size: null, containers: ["a", "b"] }), "Used by a, b")
assert.strictEqual(M.volumeUse({ name: "x", size: 5e9, containers: ["a", "b", "c"] }), "Used by a and 2 more")

// Images and volumes: biggest first, unknown sizes last; the unused ones
// and their total for Remove unused. An untagged image is named so, and
// removed by its ID; a tagged one by every tag, as an ID alone fails for an
// image with several.
const vols = [{ name: "a", size: 10, containers: ["x"] }, { name: "b", size: null, containers: [] }, { name: "c", size: 30, containers: [] }]
assert.deepStrictEqual(M.volumesBySize(vols).map((v) => v.name), ["c", "a", "b"])
assert.deepStrictEqual(M.unusedVolumes(vols).map((v) => v.name), ["b", "c"])
assert.strictEqual(M.sizeSum(M.unusedVolumes(vols)), 30)
const imgs = [{ id: "3ea06e4cb95e", name: "<none>", names: [], size: 5, containers: 0 },
  { id: "aaa", name: "docker.io/library/nginx:alpine", names: ["docker.io/library/nginx:alpine", "localhost/web:1"], size: 9, containers: 2 }]
assert.strictEqual(M.imageName(imgs[0]), "Untagged")
assert.strictEqual(M.imageName(imgs[1]), "nginx:alpine")
assert.deepStrictEqual(M.imageRefs(imgs[0]), ["3ea06e4cb95e"])
assert.deepStrictEqual(M.imageRefs(imgs[1]), ["docker.io/library/nginx:alpine", "localhost/web:1"])
assert.deepStrictEqual(M.unusedImages(imgs).map((i) => i.id), ["3ea06e4cb95e"])

// Clean up: the stopped containers (not paused ones) by name, the untagged
// images no container uses, and at most the space those images take.
const plan = M.cleanup([c({ name: "web", state: "running" }), c({ name: "old", state: "exited" }), c({ name: "new", state: "created" }), c({ name: "nap", state: "paused" })],
  imgs.concat([{ id: "bbb", name: "<none>", names: [], size: 7, containers: 1 }]))
assert.deepStrictEqual(plan, { containers: ["old", "new"], images: 1, bytes: 5 })
// Shared layers: never more than the engine's own count, plus the stopped
// containers' share.
assert.strictEqual(M.cleanup([c({ name: "old", state: "exited" })], [{ id: "x", name: "<none>", size: 40, containers: 0 }],
  { images: { reclaimable: 21 }, containers: { reclaimable: 2 } }).bytes, 23)
assert.strictEqual(M.cleanupAsk({ containers: ["old", "new"], images: 69, bytes: 12e9 }),
  "Remove 2 stopped containers, 69 untagged images and unused networks? Frees up to 12 GB.\n\nold, new\n\nVolumes and tagged images are kept.")
assert.strictEqual(M.cleanupAsk({ containers: [], images: 0, bytes: 0 }), "Remove unused networks?\n\nVolumes and tagged images are kept.")
assert.strictEqual(M.cleanupAsk({ containers: "abcdefghij".split(""), images: 0, bytes: 0 }),
  "Remove 10 stopped containers and unused networks?\n\na, b, c, d, e, f, g, h, 2 more\n\nVolumes and tagged images are kept.")
assert.strictEqual(M.busyLabel(["prune"]), "Cleaning up…")

// The list: containers in no project first, then each project by name;
// running first in each. Under its project's heading a container's name
// leaves the project out.
const list = [c({ name: "z-single", state: "exited", project: "" }), c({ name: "blog-web-1", state: "exited", project: "blog" }),
  c({ name: "blog-api-1", state: "running", project: "blog" }), c({ name: "a-single", state: "running", project: "" }), c({ name: "app_db_1", state: "running", project: "app" })]
assert.deepStrictEqual(M.group(list).map((g) => [g.project, g.containers.map((x) => x.name)]),
  [["", ["a-single", "z-single"]], ["app", ["app_db_1"]], ["blog", ["blog-api-1", "blog-web-1"]]])
assert.deepStrictEqual(M.flatten(M.group(list)).map((x) => x.name), ["a-single", "z-single", "app_db_1", "blog-api-1", "blog-web-1"])
assert.deepStrictEqual(M.group(list, true).map((g) => g.containers.length), [1, 1, 1])
assert.strictEqual(M.nameInProject(list[1]), "web-1")
assert.strictEqual(M.nameInProject(list[4]), "db_1")
assert.strictEqual(M.nameInProject(c({ name: "custom", project: "blog" })), "custom")
assert.strictEqual(M.worstRole([c({ state: "running", status: "Up 1 hour" }), c({ state: "running", health: "unhealthy" })]), "warning")
assert.strictEqual(M.worstRole([c({ state: "running", health: "unhealthy" }), c({ state: "exited", exitCode: 1 })]), "error")

// Projects: live ones before those taken down; how each stands, in words
// and a color; folders in the home folder with ~.
assert.deepStrictEqual(M.projectsSorted([{ name: "a", total: 0 }, { name: "c", total: 2 }, { name: "b", total: 1 }]).map((p) => p.name), ["b", "c", "a"])
const blog = [c({ state: "running", status: "Up 1 hour" }), c({ state: "running", status: "Up 2 seconds", restarts: 3, restartPolicy: "always", started: t - 2 }),
  c({ state: "exited", status: "Exited (1) 1 hour ago", exitCode: 1 })]
assert.deepStrictEqual(M.projectStatus({ total: 3, running: 2 }, blog, now), { text: "2 of 3 running, 1 failed, 1 restarting", role: "error" })
assert.deepStrictEqual(M.projectStatus({ total: 1, running: 1 }, [blog[0]], now), { text: "1 of 1 running", role: "success" })
assert.deepStrictEqual(M.projectStatus({ total: 2, running: 0 }, [], now), { text: "0 of 2 running", role: "" })
assert.deepStrictEqual(M.projectStatus({ total: 0, running: 0 }, [], now), { text: "Down", role: "" })
assert.strictEqual(M.homePath("/home/kyle/src/blog", "/home/kyle"), "~/src/blog")
assert.strictEqual(M.homePath("/home/kylex/blog", "/home/kyle"), "/home/kylex/blog")
assert.strictEqual(M.homePath("/srv/blog", "/home/kyle/"), "/srv/blog")

// Details: a restart policy in words; where a mount comes from.
assert.strictEqual(M.restartPolicyText("no", 0), "No")
assert.strictEqual(M.restartPolicyText("unless-stopped", 0), "Unless stopped")
assert.strictEqual(M.restartPolicyText("on-failure", 5), "On failure, up to 5 times")
assert.strictEqual(M.restartPolicyText("on-failure", 0), "On failure")
assert.strictEqual(M.mountSource({ type: "volume", name: "webdata", source: "/var/x/_data" }, "/home/k"), "webdata")
assert.strictEqual(M.mountSource({ type: "bind", source: "/home/k/src/site" }, "/home/k"), "~/src/site")
assert.strictEqual(M.mountSource({ type: "tmpfs", source: "" }, "/home/k"), "In memory")
assert.strictEqual(M.mountLine({ type: "bind", source: "/home/k/src/site", destination: "/srv", readOnly: true }, "/home/k"), "~/src/site at /srv  Read-only")
assert.strictEqual(M.mountLine({ type: "volume", name: "webdata", destination: "/data" }, "/home/k"), "webdata at /data")

// The problem mark: what counts, worst first; the bar's tooltip names them
// before the rest; only live ones light the bar; the panel lists them
// first, then the running ones, then those a failure stopped.
const up = c({ name: "web", state: "running", status: "Up 1 hour" })
const sick = c({ name: "api", state: "running", status: "Up 1 hour (unhealthy)", health: "unhealthy" })
const loop = c({ name: "worker", state: "running", status: "Up 2 seconds", restarts: 14, restartPolicy: "always", started: t - 2 })
const dead = c({ name: "migrate", state: "exited", status: "Exited (1) 1 hour ago", exitCode: 1, finished: t - 3600 })
const done = c({ name: "batch", state: "exited", status: "Exited (0) 1 hour ago", finished: t - 3600 })
assert.deepStrictEqual(M.problems([up, sick, loop, dead, done], now).map((x) => x.name), ["migrate", "api", "worker"])
assert.deepStrictEqual(M.liveProblems([up, sick, loop, dead, done], now).map((x) => x.name), ["api", "worker"])
assert.strictEqual(M.tooltip([up, sick, loop], [dead, done], now),
  "3 containers running\n2 have problems\napi: Unhealthy\nworker: Restarting\nweb")
assert.strictEqual(M.tooltip([up], [done], now), "1 container running\nweb")
assert.strictEqual(M.tooltip([], [dead], now), "")
assert.deepStrictEqual(M.panelRows([up, done, sick, dead], now).map((x) => x.name), ["api", "web", "migrate"])
// The restart window lapses 120 s after the last restart: read again then.
assert.strictEqual(M.restartLapse([up, loop], now), 118500)
assert.strictEqual(M.restartLapse([up, sick], now), -1)

// The panel's line: status, then ports, then the image, cut first.
assert.strictEqual(M.statusLine(c({ state: "running", status: "Up 1 hour", image: "docker.io/library/nginx:alpine", ports: [{ host: 8094, container: 80, proto: "tcp" }] })),
  "Running for 1 hour · 8094:80 · nginx:alpine")

// The busy words of the new actions.
assert.strictEqual(M.busyLabel(["shell", "web"]), "Opening shell…")
assert.strictEqual(M.busyLabel(["remove-volume", "spare"]), "Removing…")

// Actions: which control spins, which read ends them, what a failure says.
assert.strictEqual(M.actionVerb(["compose", "down", "shop"]), "down")
assert.strictEqual(M.busyLabel("remove"), "Removing…")
assert.deepStrictEqual(["start", "stop", "unpause", "restart", "remove"].map(M.switchesPower), [true, true, true, false, false])
assert.deepStrictEqual(["remove-image", "prune", "remove-volume", "stop", "up"].map(M.confirmedBy), ["images", "images", "volumes", "list", "list"])
assert.strictEqual(M.failedWords("stop"), "Couldn't stop")
assert.strictEqual(M.failedWords("remove-volume"), "Couldn't remove")
assert.strictEqual(M.failureText("down", "shop"), "Couldn't take down shop.")
assert.strictEqual(M.failureText("remove-image", "nginx:alpine"), "Couldn't remove nginx:alpine.")
assert.strictEqual(M.failureText("prune", ""), "Couldn't clean up.")
// A project coming up leaves its running containers be; the others start.
const upBusy = { verb: "up", label: "Starting…" }
assert.strictEqual(M.busyShown(upBusy, up), "")
assert.strictEqual(M.busyShown(upBusy, dead), "Starting…")
assert.strictEqual(M.busyShown({ verb: "down", label: "Taking down…" }, up), "Taking down…")
assert.strictEqual(M.busyShown(null, up), "")
// A failed action comes first in the panel's line.
assert.strictEqual(M.statusLine(c({ state: "running", status: "Up 1 hour", image: "nginx" }), "", "Couldn't stop"), "Couldn't stop · Running for 1 hour · nginx")

// Remove unused, one by one: an image with two tags is done with both.
const groups = [["a:1", "a:2"], ["b"], ["c"]]
let p = M.batchProgress(groups, [{ item: "a:1", removed: true, error: "" }])
assert.deepStrictEqual([p.done, p.total, p.removed, p.failed], [0, 3, [], []])
const batch = { groups, progress: p }
assert.deepStrictEqual(groups.map((g) => M.batchItemState(batch, g)), ["current", "waiting", "waiting"])
assert.strictEqual(M.batchLabel(p), "Removing 1 of 3…")
p = M.batchProgress(groups, [{ item: "a:1", removed: true }, { item: "a:2", removed: true }, { item: "b", removed: false, error: "in use" }])
assert.deepStrictEqual([p.done, p.removed, p.failed], [2, [0], [{ index: 1, error: "in use" }]])
batch.progress = p
assert.deepStrictEqual(groups.map((g) => M.batchItemState(batch, g)), ["removed", "failed", "current"])
assert.strictEqual(M.batchItemState(batch, ["d"]), "")
assert.strictEqual(M.batchLabel(p), "Removing 3 of 3…")
assert.strictEqual(M.batchLabel(M.batchProgress([["x"]], [])), "Removing…")
assert.strictEqual(M.batchFailureText("images", 1, 3), "Couldn't remove 1 of 3 unused images.")
assert.strictEqual(M.batchFailureText("volumes", 2, 5), "Couldn't remove 2 of 5 unused volumes.")

// The shown container is removed: the next one still there, else the one
// before, else the first.
const ids = (...xs) => xs.map((id) => ({ id }))
assert.strictEqual(M.neighbour(ids("a", "b", "c"), ids("a", "c"), "b"), "c")
assert.strictEqual(M.neighbour(ids("a", "b", "c"), ids("a", "b"), "c"), "b")
assert.strictEqual(M.neighbour(ids("a", "b", "c"), ids("c"), "a"), "c")
assert.strictEqual(M.neighbour(ids("a"), [], "a"), "")
assert.strictEqual(M.neighbour(ids("a"), ids("z"), "q"), "z")

// One color for a group: its worst problem, else success while all run.
assert.strictEqual(M.groupRole([up, sick]), "warning")
assert.strictEqual(M.groupRole([up, dead, sick], now), "error")
assert.strictEqual(M.groupRole([up]), "success")
assert.strictEqual(M.groupRole([up, done]), "")
assert.strictEqual(M.groupRole([]), "")

// The right-click menus, one string a group; an item in brackets is
// unavailable.
const menu = (groups) => groups.map((g) => g.map((i) => i.enabled ? i.id : "(" + i.id + ")").join(" "))
const web = { id: "w", name: "web", state: "running", ports: [{ host: 8080, container: 80 }, { host: 8443, container: 443 }] }
assert.deepStrictEqual(menu(M.containerMenu(web, null)), ["stop restart", "shell port port taskManager", "copyName", "(remove)"])
assert.deepStrictEqual(M.containerMenu(web, null)[1][2].port, web.ports[1])
assert.deepStrictEqual(menu(M.containerMenu({ ...web, state: "stopping", ports: [] }, null)), ["stop restart", "shell taskManager", "copyName", "(remove)"])
assert.deepStrictEqual(menu(M.containerMenu({ ...web, state: "paused" }, null)), ["unpause pausedStop", "", "copyName", "(remove)"])
assert.deepStrictEqual(menu(M.containerMenu({ ...web, state: "exited" }, null)), ["start", "", "copyName", "remove"])
// Its own action or its project's under way: only what changes nothing.
assert.deepStrictEqual(menu(M.containerMenu(web, { verb: "stop" })), ["(stop) (restart)", "(shell) port port taskManager", "copyName", "(remove)"])
assert.deepStrictEqual(menu(M.containerMenu({ ...web, state: "exited" }, { verb: "remove" })), ["(start)", "", "copyName", "(remove)"])
assert.deepStrictEqual(M.containerMenu(null, null), [])
assert.deepStrictEqual(menu(M.projectMenu({ running: 2, total: 2 }, "")), ["restart", "down"])
assert.deepStrictEqual(menu(M.projectMenu({ running: 1, total: 2 }, "")), ["up restart", "down"])
assert.deepStrictEqual(menu(M.projectMenu({ running: 0, total: 2 }, "")), ["up", "down"])
assert.deepStrictEqual(menu(M.projectMenu({ running: 0, total: 0 }, "")), ["up", "forget"])
assert.deepStrictEqual(menu(M.projectMenu({ running: 1, total: 2 }, "up")), ["(up) (restart)", "(down)"])
assert.deepStrictEqual(M.projectMenu(null, ""), [])
assert.deepStrictEqual(menu(M.storedMenu(true)), ["copyName", "remove"])
assert.deepStrictEqual(menu(M.storedMenu(false)), ["copyName", "(remove)"])

console.log("containers-model: ok")
