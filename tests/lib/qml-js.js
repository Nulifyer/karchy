// Load one of the shell's JavaScript libraries in Node or Bun. A library QML
// imports may start with `.pragma library` and bring in others with
// `.import "Other.js" as Other`, neither of which is JavaScript: the pragma
// is dropped and each import becomes the other file, loaded the same way.
// Returns what the file gives `module.exports`.
const fs = require("fs")
const path = require("path")

function load(file) {
  const imports = []
  const source = fs.readFileSync(file, "utf8").replace(/^\.(pragma|import)(.*)$/gm, (line, kind, rest) => {
    const found = /^\s+"([^"]+\.js)"\s+as\s+(\w+)/.exec(rest)
    if (kind === "import" && found) imports.push({ name: found[2], exports: load(path.resolve(path.dirname(file), found[1])) })
    return ""
  })
  const module = { exports: {} }
  new Function("module", ...imports.map(i => i.name), source)(module, ...imports.map(i => i.exports))
  return module.exports
}

module.exports = { load }
