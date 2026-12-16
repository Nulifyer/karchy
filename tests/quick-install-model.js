// Quick install's bar under the list while a run is on. Usage: bun tests/quick-install-model.js "$PWD"
const assert = require("assert")
const M = require("./lib/qml-js.js").load(process.argv[2] + "/shell/plugins/quick-install/Model.js")
const eq = (a, b) => assert.deepStrictEqual(a, b)

// Before the password: the prompt comes first. After it: what runs, by name.
eq(M.selectionText(0, 0, true, "install", "", ["ncdu"], true), "Installing ncdu… The password prompt comes first.")
eq(M.selectionText(0, 0, true, "install", "", ["ncdu"], false), "Installing ncdu…")
eq(M.selectionText(2, 0, true, "install", "", ["ncdu", "duf"], false), "Installing 2 apps…")
eq(M.selectionText(0, 0, true, "remove", "", ["ncdu"], true), "Removing ncdu… The password prompt comes first.")
eq(M.selectionText(0, 0, true, "remove", "", [], false), "Removing…")
// No run: the picked apps, else the last run's result.
eq(M.selectionText(0, 0, false, "install", "Ncdu installed.", [], false), "Ncdu installed.")
eq(M.selectionText(1, 0, false, "install", "", [], false), "1 app picked.")
eq(M.selectionText(3, 1, false, "install", "", [], false), "3 apps picked. 1 opens in a terminal.")
eq(M.selectionText(3, 2, false, "install", "", [], false), "3 apps picked. 2 open in a terminal.")

// "Set up for me" (D-204): an installed app's groups, Podman's ID ranges and
// its user services are each person's.
const docker = { name: "Docker" }
eq(M.needsSetup(undefined), false)
eq(M.needsSetup({ groups: [], ranges: false, userServices: [], signIn: true }), false)
eq(M.needsSetup({ groups: ["docker"] }), true)
eq(M.needsSetup({ groups: [], ranges: true }), true)
eq(M.needsSetup({ userServices: ["syncthing.service"] }), true)
eq(M.accessText(docker, undefined), "")
eq(M.accessText(docker, { groups: ["docker"], fullControl: false }),
  "Not set up for you. Docker needs you in the docker group.")
// A standard user and a group that amounts to root: said before anything is asked.
eq(M.accessText(docker, { groups: ["docker"], fullControl: true }),
  "Not set up for you. Docker needs you in the docker group. That gives you full control of this computer, so an administrator has to approve it.")
eq(M.accessText({ name: "Podman" }, { groups: [], ranges: true }), "Not set up for you. Podman needs ID ranges for your containers.")
eq(M.accessText({ name: "Syncthing" }, { userServices: ["syncthing.service"] }),
  "Not set up for you. Syncthing.service isn't turned on for you.")
eq(M.accessText(docker, { groups: [], signIn: true }),
  "Sign out and back in to finish: your new group applies from your next sign-in.")
eq(M.fullControlText({ name: "kid", fullName: "Kid" }, { groups: ["docker"] }),
  "Adding Kid to docker gives them full control of this computer. An administrator has to approve it.")
eq(M.fullControlText({ name: "kid", fullName: "" }, { groups: ["libvirt"] }),
  "Adding kid to libvirt gives them full control of this computer. An administrator has to approve it.")
// What installing sets up: a standard user gets a group that amounts to root
// (`held`) with the install, and is told what it gives and who approves.
const dockerApp = { name: "Docker", setup: { services: ["docker.socket"], groups: ["docker"] } }
eq(M.setupLines(dockerApp, true), ["Turns on docker.socket and adds you to the docker group (from your next sign-in)."])
eq(M.setupLines(dockerApp, true, []), ["Turns on docker.socket and adds you to the docker group (from your next sign-in)."])
eq(M.setupLines(dockerApp, true, ["docker", "libvirt"]), ["Turns on docker.socket and adds you to the docker group (from your next sign-in).",
  "Being in the docker group gives you full control of this computer, so an administrator has to approve it."])
eq(M.setupLines({ name: "GameMode", setup: { groups: ["gamemode"] } }, true, ["docker", "libvirt"]),
  ["Adds you to the gamemode group (from your next sign-in)."])
// Installing as a standard user: the groups the warning names before the
// install starts. None for an administrator or someone already in the group
// (`held` is empty), for an ordinary group, or for an app the terminal installs.
const catalogApps = [
  { id: "docker", name: "Docker", source: "arch", setup: { groups: ["docker"] } },
  { id: "virtual-machine-manager", name: "Virtual Machine Manager", source: "arch", setup: { groups: ["libvirt"] } },
  { id: "gamemode", name: "GameMode", source: "arch", setup: { groups: ["gamemode"] } },
  { id: "firefox", name: "Firefox", source: "arch" },
  { id: "built", name: "Built", source: "aur", setup: { groups: ["docker"] } }
]
eq(M.fullControlGroups(catalogApps, ["docker"], ["docker", "libvirt"]), ["docker"])
eq(M.fullControlGroups(catalogApps, ["firefox", "docker", "virtual-machine-manager"], ["docker", "libvirt"]), ["docker", "libvirt"])
eq(M.fullControlGroups(catalogApps, ["docker", "virtual-machine-manager"], ["libvirt"]), ["libvirt"])
eq(M.fullControlGroups(catalogApps, ["docker"], []), [])
eq(M.fullControlGroups(catalogApps, ["gamemode", "firefox", "built"], ["docker", "libvirt"]), [])
eq(M.fullControlText({ name: "kid", fullName: "Kid" }, { groups: ["docker", "libvirt"] }),
  "Adding Kid to docker and libvirt gives them full control of this computer. An administrator has to approve it.")
// Its run, in the row and in the bar. A new group applies from the next sign-in.
eq(M.progressText({ state: "working" }, "setup"), "Setting up…")
eq(M.progressText({ state: "done", reason: "signin" }, "setup"), "Set up for you. Sign out and back in to use it.")
eq(M.progressText({ state: "done", reason: "" }, "setup"), "Set up for you")
eq(M.progressText({ state: "cancelled", reason: "the password prompt was closed" }, "setup"), "Not set up: the password prompt was closed")
eq(M.progressText({ state: "done" }, "install"), "Installed")
eq(M.selectionText(0, 0, true, "setup", "", ["Docker"], true), "Setting up Docker for you… The password prompt comes first.")
eq(M.runText([{ name: "Docker", state: "done" }], "setup"), "Docker set up for you.")
eq(M.runText([{ name: "Docker", state: "cancelled" }], "setup"), "Nothing was changed.")
// Offline before the password (karchy-quick-install apply): Updates' words.
eq(M.progressText({ state: "failed", reason: "offline" }, "install"), "Not installed: this computer is offline")
eq(M.runText([{ name: "A", state: "failed", reason: "offline" }, { name: "B", state: "failed", reason: "offline" }], "install"),
  "Couldn't reach the package repositories: this computer is offline. Connect to a network and try again.")

// An app's right-click menu: "(name)" where it can't be chosen, "*" where it
// is ticked, "|" between groups.
const menu = (app, row) => M.appMenu(app, Object.assign({ loaded: true }, row))
  .map(g => g.map(e => (e.enabled ? e.id : "(" + e.id + ")") + (e.checked ? "*" : "")).join(" ")).join(" | ")
eq(menu({}, {}), "install pick | ")
eq(menu({}, { picked: true }), "install pick* | ")
eq(menu({}, { installed: true, hasWindow: true }), "open pick | remove")
eq(menu({}, { installed: true }), "pick | remove")
eq(menu({}, { installed: true, hasWindow: true, needsSetup: true }), "setup pick | remove")
eq(menu({ required: "Settings" }, { installed: true, hasWindow: true }), "open | ")
// A run is on: an app that isn't in it still opens.
eq(menu({}, { applying: true }), "(install) (pick) | ")
eq(menu({}, { installed: true, hasWindow: true, applying: true }), "open (pick) | (remove)")
eq(menu({}, { installed: true, hasWindow: true, applying: true, busy: true }), "(open) (pick) | (remove)")
// Not a link row, and not before it is known what is installed.
eq(menu({ link: "category" }, {}), "")
eq(M.appMenu({}, { loaded: false }), [])
console.log("quick-install-model: ok")
