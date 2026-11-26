// Quick install's bar under the list while a run is on. Usage: bun tests/quick-install-model.js "$PWD"
const assert = require("assert")
const M = require(process.argv[2] + "/shell/plugins/quick-install/Model.js")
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
console.log("quick-install-model: ok")
