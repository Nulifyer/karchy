// Run a QML file's own functions and signal handlers in Node or Bun, without
// Qt: the code is cut out of the file as it is and run against stand-ins for
// the objects it names (timers, processes, other services), so a test checks
// what the service decides, not how it is drawn.
//
//   const qml = require("./lib/qml-handlers.js").read(file)
//   const state = { lockRequested: true, wakeProcess: { running: false }, ... }
//   qml.define(state, ["runWake", "armBlankTimer"])     // the file's functions
//   const fire = qml.handler(state, "idleBlankTimer", "onTriggered")
//   fire()
//
// `state` stands for the file's root object: its properties are the root's,
// `root` is itself, and an object the file refers to by id is a property
// named after the id. A handler runs with its own object's properties in
// scope too (`interval` in a Timer's onTriggered), from state[id].
const fs = require("fs")
const vm = require("vm")

// The text between the brace at `open` and its match.
function braced(source, open) {
  let depth = 1, end = open + 1
  for (; depth > 0 && end < source.length; end++) {
    if (source[end] === "{") depth++
    else if (source[end] === "}") depth--
  }
  if (depth > 0) throw new Error("unbalanced braces")
  return source.slice(open + 1, end - 1)
}

function read(file) {
  const source = fs.readFileSync(file, "utf8")

  function context(state) {
    if (!vm.isContext(state)) {
      state.root = state
      vm.createContext(state)
    }
    return state
  }

  // A function of the file's, with or without a return type.
  function functionSource(name) {
    const found = new RegExp("^ *function " + name + "\\(([^)]*)\\)(?:: *\\w+)? *\\{", "m").exec(source)
    if (!found) throw new Error("no function " + name + " in " + file)
    return "function " + name + "(" + found[1] + ") {" + braced(source, found.index + found[0].length - 1) + "}"
  }

  function define(state, names) {
    for (const name of names) vm.runInContext(functionSource(name), context(state))
    return state
  }

  // `<name>:` of the object with `id: <id>`, as a function of the handler's
  // own arguments.
  function handler(state, id, name) {
    const at = new RegExp("^ *id: " + id + "$", "m").exec(source)
    if (!at) throw new Error("no id " + id + " in " + file)
    const rest = source.slice(at.index)
    const found = new RegExp("^ *" + name + ": *(?:function *\\(([^)]*)\\) *)?(\\{)?", "m").exec(rest)
    if (!found) throw new Error("no " + name + " in " + id)
    const start = found.index + found[0].length
    const body = found[2] ? braced(rest, start - 1) : rest.slice(start, rest.indexOf("\n", start))
    const run = vm.runInContext("(function(self, args) { with (self) { return (function(" + (found[1] || "") + ") {" + body + "\n}).apply(self, args) } })", context(state))
    return (...args) => run(state[id] || {}, args)
  }

  // A one-line property binding of the object with `id: <id>`, evaluated now.
  function binding(state, id, name) {
    const at = new RegExp("^ *id: " + id + "$", "m").exec(source)
    if (!at) throw new Error("no id " + id + " in " + file)
    const found = new RegExp("^ *" + name + ": *(.+)$", "m").exec(source.slice(at.index))
    if (!found) throw new Error("no " + name + " in " + id)
    return vm.runInContext("(" + found[1] + ")", context(state))
  }

  return { source, define, handler, binding }
}

// Stand-ins for a Timer and a Process.
function timer(properties) {
  return Object.assign({
    running: false, interval: 0, restarts: 0,
    start() { this.running = true },
    restart() { this.running = true; this.restarts++ },
    stop() { this.running = false }
  }, properties)
}
function process(properties) {
  return Object.assign({ running: false }, properties)
}

module.exports = { read, timer, process }
