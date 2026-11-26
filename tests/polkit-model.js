// The password prompt's words and its order of requests. Usage: node tests/polkit-model.js "$PWD"
const assert = require("assert")
const M = require(process.argv[2] + "/shell/plugins/polkit/PolkitModel.js")
const eq = (a, b) => assert.deepStrictEqual(a, b)

// What the prompt is for: polkit's message, except pkexec's, which is shortened.
eq(M.authorizationLabel("Authentication is needed to run `/usr/bin/id' as the super user"), "Authorize running '/usr/bin/id'")
eq(M.authorizationLabel("Authentication is required to run '/usr/bin/true' as root"), "Authorize running '/usr/bin/true'")
eq(M.authorizationLabel("Change which DNS servers this computer uses"), "Change which DNS servers this computer uses")
eq(M.authorizationLabel(""), "")

// Whose password: a person's account name; nothing for a group or a bare id.
eq(M.identityName({ string: "unix-user:tester", isGroup: false }), "tester")
eq(M.identityName({ string: "wheel", isGroup: true }), "")
eq(M.identityName({ string: "unix-user:1000" }), "")
eq(M.identityName(null), "")

// Requests: the newest is asked, and the one before it comes back after.
const a = { n: "a" }, b = { n: "b" }, c = { n: "c" }
let list = []
eq(M.current(list), null)
list = M.withRequest(list, a); eq(M.current(list), a)
list = M.withRequest(list, b); eq(M.current(list), b)
eq(M.withRequest(list, b), list)                       // the same request twice is one
eq(M.withRequest(list, null), list)
list = M.withRequest(list, c); eq(list, [a, b, c])
// Cancelling or answering one leaves the others as they were.
eq(M.withoutRequest(list, c), [a, b]); eq(M.current(M.withoutRequest(list, c)), b)
eq(M.withoutRequest(list, a), [b, c]); eq(M.current(M.withoutRequest(list, a)), c)
eq(M.withoutRequest(M.withoutRequest(list, c), b), [a])
eq(M.withoutRequest([a], a), []); eq(M.withoutRequest([a], b), [a])

console.log("polkit-model: ok")
