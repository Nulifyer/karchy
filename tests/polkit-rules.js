// Runs polkit's JavaScript rules files (/usr/share/polkit-1/rules.d) against
// every action and every kind of subject, for tests/root-surface.py: what a
// rule loosens is learnt by running it, not by reading it.
// Usage: node|bun tests/polkit-rules.js <cases.json> <rules file>...
// cases.json: {"actions": [ids], "details": {id: [{key: value}...]}}
// Prints one JSON array: every answer other than "not handled" a rule gave,
// as {file, action, details, subject: {local, active, wheel, user}, result}.
const fs = require("fs")

const [casesFile, ...files] = process.argv.slice(2)
const cases = JSON.parse(fs.readFileSync(casesFile, "utf8"))
const Result = {
  NO: "no", YES: "yes", AUTH_SELF: "auth_self", AUTH_SELF_KEEP: "auth_self_keep",
  AUTH_ADMIN: "auth_admin", AUTH_ADMIN_KEEP: "auth_admin_keep", NOT_HANDLED: null,
}
const subjects = []
for (const local of [true, false])
  for (const active of [true, false])
    for (const wheel of [true, false])
      for (const user of ["ada", "root"])
        subjects.push({ local, active, wheel, user })

const out = []
for (const file of files) {
  const rules = []
  const polkit = {
    Result,
    addRule: (f) => rules.push(f),
    addAdminRule: () => { throw new Error(`${file}: addAdminRule names who an administrator is; karchy leaves that to polkit`) },
    log: () => {},
    spawn: () => { throw new Error(`${file}: a rule that runs a program`) },
  }
  new Function("polkit", fs.readFileSync(file, "utf8"))(polkit)
  for (const action of cases.actions) {
    for (const details of [{}, ...(cases.details[action] || [])]) {
      for (const s of subjects) {
        const subject = {
          local: s.local, active: s.active, user: s.user, pid: 4242, session: "c1", system_unit: "",
          isInGroup: (g) => (g === "wheel" ? s.wheel : false),
          isInNetGroup: () => false,
        }
        const a = { id: action, lookup: (k) => (k in details ? details[k] : undefined) }
        for (const rule of rules) {
          const r = rule(a, subject)
          if (r !== undefined && r !== null) {
            out.push({ file: file.split("/").pop(), action, details, subject: s, result: r })
            break
          }
        }
      }
    }
  }
}
process.stdout.write(JSON.stringify(out))
