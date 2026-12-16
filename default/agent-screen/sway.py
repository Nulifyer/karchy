"""What sway says about an agent's screen: its windows with their exact places
and the programs they belong to, and the events when one opens or closes."""

import json
import socket
import struct

COMMAND, WORKSPACES, SUBSCRIBE, TREE = 0, 1, 2, 4
WINDOW_EVENT = 0x80000003


class SwayError(Exception):
    pass


class Sway:
    def __init__(self, path):
        self.sock = socket.socket(socket.AF_UNIX)
        self.sock.connect(path)

    def send(self, kind, payload=""):
        data = payload.encode()
        self.sock.sendall(b"i3-ipc" + struct.pack("=II", len(data), kind) + data)

    def receive(self):
        head = self.exactly(14)
        size, kind = struct.unpack("=II", head[6:])
        return kind, json.loads(self.exactly(size))

    def exactly(self, size):
        data = b""
        while len(data) < size:
            chunk = self.sock.recv(size - len(data))
            if not chunk:
                raise SwayError("sway has gone")
            data += chunk
        return data

    def ask(self, kind, payload=""):
        self.send(kind, payload)
        return self.receive()[1]

    def command(self, text):
        for answer in self.ask(COMMAND, text):
            if not answer.get("success"):
                raise SwayError(answer.get("error", text))

    def windows(self):
        """Every window, the one used last first: {id, app, title, pid, kind,
        x, y, width, height, focused, visible, workspace, x11}."""
        found = []

        def walk(node, workspace, order):
            if node["type"] == "workspace":
                workspace = node
            if node.get("pid") and node["type"] in ("con", "floating_con"):
                rect, inner = node["rect"], node["window_rect"]
                props = node.get("window_properties") or {}
                found.append({"id": node["id"], "app": node.get("app_id") or props.get("class") or "", "title": node.get("name") or "",
                              "pid": node["pid"], "kind": "dialog" if node["type"] == "floating_con" else "window",
                              "x": rect["x"] + inner["x"], "y": rect["y"] + inner["y"],
                              "width": inner["width"] or rect["width"], "height": inner["height"] or rect["height"],
                              "focused": node["focused"], "visible": node.get("visible", False),
                              "workspace": workspace and workspace["name"], "x11": node.get("shell") == "xwayland",
                              "toplevel": node.get("foreign_toplevel_identifier"), "order": order})
            rank = {ident: n for n, ident in enumerate(node.get("focus", []))}
            for child in [*node["nodes"], *node["floating_nodes"]]:
                walk(child, workspace, (*order, rank.get(child["id"], 99)))

        walk(self.ask(TREE), None, ())
        found.sort(key=lambda w: w.pop("order"))
        return found

    def focused_workspace(self):
        return next((w["name"] for w in self.ask(WORKSPACES) if w["focused"]), "1")

    def close(self):
        self.sock.close()


def events(path, heard):
    """Call heard(change, window id) for each window event until sway goes."""
    sway = Sway(path)
    sway.ask(SUBSCRIBE, '["window"]')
    try:
        while True:
            kind, data = sway.receive()
            if kind == WINDOW_EVENT:
                heard(data["change"], data["container"])
    except (OSError, SwayError):
        return
