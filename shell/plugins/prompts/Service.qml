import QtQuick
import Quickshell
import Quickshell.Io
import "PromptModel.js" as Model

// The shell's prompt service (D-245, D-246): questions other programs ask
// the person, drawn as the shell's card. A program connects to
// $XDG_RUNTIME_DIR/karchy-prompt.sock, writes a request as a line of JSON
// and reads the answer as one line (PromptModel.js has both). Closing its
// end takes the question back, and the card closes; the shell closing it
// (a restart) leaves the program to ask in its own way.
//
// A message is answered and the connection closed. A password, or a
// message marked `keep`, leaves the connection open: the card waits, busy,
// for the program's next question on it (the same password asked again,
// with `wrong`) or for the program to close it. A cancelled password's
// card doesn't wait: it is gone the moment Cancel or Escape is pressed.
//
// Programs that ask here: karchy-message-dialog, the GTK 3 module that hands
// GTK 3 apps' message dialogs over (VS Code's "Save changes?"); karchy-
// prompter, the keyring's and the SSH agent's password prompt; and
// karchy-pinentry, GPG's.
Item {
  id: root

  // Injected by karchy-shell (the first-party service loader).
  property var shell: null

  readonly property string socketPath: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/karchy-prompt.sock"

  // The questions being asked: { id, request, connection, busy }, oldest
  // first. One per connection: a program's next question replaces it.
  property var asked: []
  property int nextId: 1
  readonly property var messages: asked.filter(function(e) { return e.request.kind === "message" })
  readonly property var passwords: asked.filter(function(e) { return e.request.kind === "password" })
  // The newest question's window, for tools/shell-render.
  readonly property var activeWindow: windows.instances.length ? windows.instances[windows.instances.length - 1] : null

  function entryOf(connection) {
    for (var i = 0; i < asked.length; i++)
      if (connection && asked[i].connection === connection) return asked[i]
    return null
  }

  function ask(connection, request) {
    var old = entryOf(connection)
    // The same card asks again (a password refused): it keeps its id, so
    // its window or dialog stays where it is.
    var entry = { id: old ? old.id : String(nextId++), request: request, connection: connection, busy: false }
    if (old) asked = asked.map(function(e) { return e === old ? entry : e })
    else asked = asked.concat([entry])
    return entry
  }

  // Sends the answer. A question that keeps its connection waits, busy;
  // any other is forgotten and its connection closed.
  function answer(id, line) {
    var entry = null
    for (var i = 0; i < asked.length; i++)
      if (asked[i].id === id) entry = asked[i]
    if (!entry || entry.busy) return
    var open = !!entry.connection && entry.connection.connected
    if (open) {
      entry.connection.write(line)
      entry.connection.flush()
    }
    if (open && entry.request.keep) {
      var waiting = { id: entry.id, request: entry.request, connection: entry.connection, busy: true }
      asked = asked.map(function(e) { return e === entry ? waiting : e })
      return
    }
    asked = asked.filter(function(e) { return e !== entry })
    if (open) entry.connection.connected = false
  }

  // The person cancelled: the answer is sent and the question is gone at
  // once, whatever the program does next. A connection the program keeps
  // stays open, for its next question or for it to close.
  function cancel(id, line) {
    var entry = null
    for (var i = 0; i < asked.length; i++)
      if (asked[i].id === id) entry = asked[i]
    if (!entry || entry.busy) return
    var open = !!entry.connection && entry.connection.connected
    if (open) {
      entry.connection.write(line)
      entry.connection.flush()
    }
    asked = asked.filter(function(e) { return e !== entry })
    if (open && !entry.request.keep) entry.connection.connected = false
  }

  // The program took its question back, or went away.
  function forget(connection) {
    asked = asked.filter(function(e) { return e.connection !== connection })
  }

  // tools/shell-render: a question from no program, `payload` being the
  // request as a program sends it.
  function open(payload) {
    var request = Model.request(typeof payload === "string" ? payload : JSON.stringify(payload))
    if (request) ask(null, request)
  }

  SocketServer {
    active: true
    path: root.socketPath

    handler: Socket {
      id: connection

      onConnectedChanged: if (!connected) root.forget(connection)

      parser: SplitParser {
        splitMarker: "\n"
        onRead: function(data) {
          var request = Model.request(String(data))
          if (!request) {
            // Not a question the shell can ask: the program asks in its
            // own way.
            root.forget(connection)
            connection.connected = false
            return
          }
          root.ask(connection, request)
        }
      }
    }
  }

  Variants {
    id: windows
    model: root.messages

    MessageWindow {
      service: root
    }
  }

  // Loaded apart: without a layer-shell compositor (tools/shell-render
  // draws offscreen) the overlay can't be made, and the messages still are.
  Loader {
    id: passwordPrompt
    source: "PasswordPrompt.qml"
    onLoaded: {
      item.service = root
      item.requests = Qt.binding(function() { return root.passwords })
    }
  }
}
