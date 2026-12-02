import QtQuick
import Quickshell
import Quickshell.Io
import "PromptModel.js" as Model

// The shell's prompt service (D-245): questions other programs ask the
// person, drawn as the shell's card. A program connects to
// $XDG_RUNTIME_DIR/karchy-prompt.sock, writes one request as a line of JSON
// and reads the answer as one line (PromptModel.js has both). Closing its
// end takes the question back, and the card closes; the shell closing it
// (a restart) leaves the program to ask in its own way.
//
// Programs that ask here: karchy-message-dialog, the GTK 3 module that
// hands GTK 3 apps' message dialogs over (VS Code's "Save changes?").
Item {
  id: root

  // Injected by karchy-shell (the first-party service loader).
  property var shell: null

  readonly property string socketPath: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/karchy-prompt.sock"

  // The questions being asked: { id, request, connection }, oldest first.
  property var asked: []
  property int nextId: 1
  // The newest question's window, for tools/shell-render.
  readonly property var activeWindow: windows.instances.length ? windows.instances[windows.instances.length - 1] : null

  function ask(connection, request) {
    var entry = { id: String(nextId++), request: request, connection: connection }
    asked = asked.concat([entry])
    return entry
  }

  // Sends the answer, closes the connection and forgets the question.
  function answer(id, line) {
    var entry = null
    for (var i = 0; i < asked.length; i++)
      if (asked[i].id === id) entry = asked[i]
    if (!entry) return
    asked = asked.filter(function(e) { return e.id !== id })
    if (entry.connection && entry.connection.connected) {
      entry.connection.write(line)
      entry.connection.flush()
      entry.connection.connected = false
    }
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

      // One question per connection; anything after it is ignored.
      property bool asking: false

      onConnectedChanged: if (!connected) root.forget(connection)

      parser: SplitParser {
        splitMarker: "\n"
        onRead: function(data) {
          if (connection.asking) return
          var request = Model.request(String(data))
          if (!request) {
            // Not a question the shell can ask: the program asks in its
            // own way.
            connection.connected = false
            return
          }
          connection.asking = true
          root.ask(connection, request)
        }
      }
    }
  }

  Variants {
    id: windows
    model: root.asked.filter(function(e) { return e.request.kind === "message" })

    MessageWindow {
      service: root
    }
  }
}
