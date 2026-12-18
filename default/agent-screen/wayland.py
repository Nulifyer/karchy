"""A small Wayland client for an agent's screen: a pointer and a keyboard of
its own (wlr-virtual-pointer, virtual-keyboard) and copies of the picture
(wlr-screencopy). It speaks the protocol itself, so the package needs no
compiled part and no Wayland binding.

One connection stays open for as long as the screen runs: the pointer must
not go away between two commands, or an open menu loses it.
"""

import array
import ctypes
import ctypes.util
import mmap
import os
import select
import socket
import struct
import time

LEFT, RIGHT, MIDDLE = 0x110, 0x111, 0x112
SHIFT, CTRL, ALT, SUPER = 1, 4, 8, 64
# Keys a US keyboard doesn't have but Chromium knows, for other characters: it
# drops what comes from a code it has no name for.
SPARE = [86, 89, 90, 91, 92, 93, 94, 122, 123, 124, *range(183, 195)]
# The pixel formats a copy of the screen comes in, as wl_shm names them: the
# compositor picks the one its renderer reads back fastest. That is 4-byte
# XRGB8888 when sway draws without the graphics card, and 3-byte BGR888 with
# NVIDIA's GL. Each is the byte order in memory, as (blue, green, red, size).
FORMATS = {
    0: (0, 1, 2, 4),           # ARGB8888
    1: (0, 1, 2, 4),           # XRGB8888
    0x34324241: (2, 1, 0, 4),  # ABGR8888
    0x34324258: (2, 1, 0, 4),  # XBGR8888
    0x34324742: (2, 1, 0, 3),  # BGR888
    0x34324752: (0, 1, 2, 3),  # RGB888
}


class WaylandError(Exception):
    pass


def now():
    return time.monotonic_ns() // 1_000_000 & 0xFFFFFFFF


class Connection:
    def __init__(self, path):
        self.sock = socket.socket(socket.AF_UNIX)
        self.sock.connect(path)
        self.sock.settimeout(10)
        self.next_id = 2
        self.handlers = {1: self.display_event}
        self.buffer = b""
        self.globals = {}
        self.registry = self.new(self.registry_event)
        self.send(1, 1, "n", self.registry)
        self.roundtrip()

    # ---- messages

    def new(self, handler=None):
        ident, self.next_id = self.next_id, self.next_id + 1
        self.handlers[ident] = handler or (lambda opcode, data: None)
        return ident

    def send(self, ident, opcode, signature="", *args, fds=()):
        body = b""
        for kind, value in zip(signature, args):
            if kind == "i":
                body += struct.pack("=i", value)
            elif kind == "f":
                body += struct.pack("=i", round(value * 256))
            elif kind == "s":
                text = value.encode() + b"\0"
                body += struct.pack("=I", len(text)) + text + b"\0" * (-len(text) % 4)
            else:
                body += struct.pack("=I", value & 0xFFFFFFFF)
        message = struct.pack("=II", ident, (len(body) + 8) << 16 | opcode) + body
        ancillary = [(socket.SOL_SOCKET, socket.SCM_RIGHTS, array.array("i", fds))] if fds else []
        self.sock.sendmsg([message], ancillary)

    def dispatch(self, timeout=10):
        """Handle what has arrived, waiting for at least one message."""
        if not select.select([self.sock], [], [], timeout)[0]:
            return False
        chunk = self.sock.recv(65536)
        if not chunk:
            raise WaylandError("the screen's compositor has gone")
        self.buffer += chunk
        while len(self.buffer) >= 8:
            ident, word = struct.unpack_from("=II", self.buffer)
            size, opcode = word >> 16, word & 0xFFFF
            if len(self.buffer) < size:
                break
            data, self.buffer = self.buffer[8:size], self.buffer[size:]
            handler = self.handlers.get(ident)
            if handler:
                handler(opcode, data)
        return True

    def until(self, done, timeout=10):
        end = time.monotonic() + timeout
        while not done():
            left = end - time.monotonic()
            if left <= 0 or not self.dispatch(left):
                return False
        return True

    def roundtrip(self):
        answered = []
        self.send(1, 0, "n", self.new(lambda opcode, data: answered.append(1)))
        if not self.until(lambda: answered):
            raise WaylandError("the screen's compositor did not answer")

    def display_event(self, opcode, data):
        if opcode == 0:
            ident, code, size = struct.unpack_from("=III", data)
            raise WaylandError(data[12:12 + size - 1].decode(errors="replace"))
        if opcode == 1:
            self.handlers.pop(struct.unpack("=I", data)[0], None)

    def registry_event(self, opcode, data):
        if opcode == 0:
            name, size = struct.unpack_from("=II", data)
            interface = data[8:8 + size - 1].decode()
            version = struct.unpack_from("=I", data, 8 + size + (-size % 4))[0]
            self.globals.setdefault(interface, (name, version))

    def bind(self, interface, version, handler=None):
        if interface not in self.globals:
            raise WaylandError(f"the compositor has no {interface}")
        name, offered = self.globals[interface]
        ident = self.new(handler)
        self.send(self.registry, 0, "usun", name, interface, min(version, offered), ident)
        return ident

    def close(self):
        self.sock.close()


# ---- Keyboard

class Keymap:
    """A US keymap with one more key for each other character typed."""

    def __init__(self):
        lib = ctypes.CDLL(ctypes.util.find_library("xkbcommon") or "libxkbcommon.so.0")
        for name, result in (("xkb_context_new", ctypes.c_void_p), ("xkb_keymap_new_from_names", ctypes.c_void_p),
                             ("xkb_keymap_new_from_string", ctypes.c_void_p), ("xkb_keymap_get_as_string", ctypes.c_char_p)):
            getattr(lib, name).restype = result
        self.lib = lib
        self.context = ctypes.c_void_p(lib.xkb_context_new(0))
        rules = (ctypes.c_char_p * 5)(b"evdev", b"pc105", b"us", b"", b"")
        keymap = ctypes.c_void_p(lib.xkb_keymap_new_from_names(self.context, rules, 0))
        if not keymap:
            raise WaylandError("no US keyboard layout is installed (xkeyboard-config)")
        self.base = lib.xkb_keymap_get_as_string(keymap, 1).decode()
        self.extra = {}
        self.codes = {}   # keysym name → (evdev code, modifiers)
        self.keymap = keymap
        self.read_codes()

    def read_codes(self):
        lib, keymap = self.lib, self.keymap
        # X11 apps know no key codes past 255.
        low, high = lib.xkb_keymap_min_keycode(keymap), min(lib.xkb_keymap_max_keycode(keymap), 255)
        symbols = ctypes.POINTER(ctypes.c_uint32)()
        name = ctypes.create_string_buffer(64)
        for level, modifiers in ((0, 0), (1, SHIFT)):
            for code in range(low, high + 1):
                if code - 8 in SPARE:
                    continue  # another character's, once one is typed
                if lib.xkb_keymap_key_get_syms_by_level(keymap, code, 0, level, ctypes.byref(symbols)) == 1:
                    lib.xkb_keysym_get_name(symbols[0], name, 64)
                    self.codes.setdefault(name.value.decode(), (code - 8, modifiers))

    def of_char(self, char):
        """(evdev code, modifiers) of a character, adding a key when the US
        layout has none. The second value returned says the keymap changed."""
        name = {"\n": "Return", "\t": "Tab"}.get(char) or self.symbol(char)
        if name in self.codes:
            return self.codes[name], False
        if char in self.extra:
            return (self.extra[char], 0), False
        free = [c for c in SPARE if c not in self.extra.values()]
        if not free:
            self.extra.clear()
            free = SPARE
        self.extra[char] = free[0]
        return (free[0], 0), True

    def needs_key(self, char):
        return char not in "\n\t" and self.symbol(char) not in self.codes

    def make_room(self, text):
        """Forget the spare keys when this text needs more than are free."""
        wanted = {c for c in text if self.needs_key(c)}
        if len(wanted | set(self.extra)) > len(SPARE):
            self.extra.clear()

    def symbol(self, char):
        name = ctypes.create_string_buffer(64)
        symbol = self.lib.xkb_utf32_to_keysym(ord(char))
        if not symbol:
            raise WaylandError(f"no key types {char!r}")
        self.lib.xkb_keysym_get_name(symbol, name, 64)
        return name.value.decode()

    def text(self):
        """The keymap, each extra character on the spare key it was given: a
        later definition of a key replaces the one before."""
        if not self.extra:
            return self.base
        name = self.lib.xkb_keymap_key_get_name
        name.restype = ctypes.c_char_p
        keys = "".join(f'  key <{name(self.keymap, code + 8).decode()}> {{ type= "ONE_LEVEL", [ U{ord(char):04X} ] }};\n'
                       for char, code in self.extra.items())
        start = self.base.index("xkb_symbols")
        end = self.base.index("\n};", start) + 1
        text = self.base[:end] + keys + self.base[end:]
        if not self.lib.xkb_keymap_new_from_string(self.context, text.encode(), 1, 0):
            raise WaylandError("the keyboard map could not be made")
        return text


def memory(data):
    fd = os.memfd_create("karchy-agent-screen", os.MFD_CLOEXEC)
    os.write(fd, data)
    return fd


class Input:
    """The screen's own pointer and keyboard."""

    def __init__(self, connection, width, height):
        self.c, self.width, self.height = connection, width, height
        seat = connection.bind("wl_seat", 1)
        pointers = connection.bind("zwlr_virtual_pointer_manager_v1", 1)
        self.pointer = connection.new()
        connection.send(pointers, 0, "nn", seat, self.pointer)
        keyboards = connection.bind("zwp_virtual_keyboard_manager_v1", 1)
        self.keyboard = connection.new()
        connection.send(keyboards, 0, "nn", seat, self.keyboard)
        self.keymap = Keymap()
        self.held = {}        # evdev code → modifiers it adds
        self.buttons = set()
        self.at = (width // 2, height // 2)
        self.acted = None     # when the first button, notch or key since this was cleared went down
        self.upload()
        self.move(*self.at)

    def upload(self):
        data = self.keymap.text().encode() + b"\0"
        fd = memory(data)
        self.c.send(self.keyboard, 0, "uu", 1, len(data), fds=[fd])
        os.close(fd)
        self.c.roundtrip()

    # ---- pointer

    def move(self, x, y):
        self.c.send(self.pointer, 1, "uuuuu", now(), int(x), int(y), self.width, self.height)
        self.c.send(self.pointer, 4)
        self.c.roundtrip()
        self.at = (x, y)

    def glide(self, x, y, steps=6, pause=0.012):
        """Cross the screen as a hand does, for a drag."""
        x0, y0 = self.at
        for step in range(1, steps + 1):
            self.move(round(x0 + (x - x0) * step / steps), round(y0 + (y - y0) * step / steps))
            time.sleep(pause)

    def arrive(self, x, y, pause=0.015):
        """Be there without crossing what lies between: a menu closes when the
        pointer passes its neighbour. The last steps are small, as a hand's."""
        for away in (3, 2, 1, 0):
            self.move(x - away if x >= away else x + away, y)
            time.sleep(pause)

    def act(self):
        self.acted = self.acted or time.monotonic()

    def button(self, button, down):
        self.act()
        (self.buttons.add if down else self.buttons.discard)(button)
        self.c.send(self.pointer, 2, "uuu", now(), button, int(down))
        self.c.send(self.pointer, 4)
        self.c.roundtrip()

    def scroll(self, steps, sideways=False):
        """One wheel notch at a time; down and right are positive."""
        for _ in range(abs(steps)):
            self.act()
            way = 1 if steps > 0 else -1
            self.c.send(self.pointer, 5, "u", 0)
            self.c.send(self.pointer, 7, "uufi", now(), int(sideways), 15.0 * way, way)
            self.c.send(self.pointer, 4)
            self.c.roundtrip()
            time.sleep(0.03)

    # ---- keyboard

    def modifiers(self, extra=0):
        value = extra
        for added in self.held.values():
            value |= added
        self.c.send(self.keyboard, 2, "uuuu", value, 0, 0, 0)

    def key(self, code, down):
        self.act()
        self.c.send(self.keyboard, 1, "uuu", now(), code, int(down))

    def tap(self, codes, modifiers=0, hold=0.03):
        """Press keys in order and let go in reverse."""
        masks = {29: CTRL, 97: CTRL, 42: SHIFT, 54: SHIFT, 56: ALT, 100: ALT, 125: SUPER, 126: SUPER}
        value = modifiers
        if modifiers & SHIFT:
            self.key(42, True)
        # A key means what the modifiers said before it.
        self.modifiers(value)
        for code in codes:
            self.key(code, True)
            if code in masks:
                value |= masks[code]
                self.modifiers(value)
        self.c.roundtrip()
        time.sleep(hold)
        for code in reversed(codes):
            self.key(code, False)
            value &= ~masks.get(code, 0)
        if modifiers & SHIFT:
            self.key(42, False)
        self.modifiers()
        self.c.roundtrip()

    def hold(self, code, modifier, down):
        self.key(code, down)
        if down:
            self.held[code] = modifier
        else:
            self.held.pop(code, None)
        self.modifiers()
        self.c.roundtrip()

    def type(self, text, pause=0.012):
        # In parts that need no more keys than there are to spare, so the
        # keymap changes once for each and not while its keys are on the way.
        parts, extra = [""], set()
        for char in text:
            self.keymap.symbol(char) if char not in "\n\t" else None
            if self.keymap.needs_key(char) and char not in extra:
                if len(extra) == len(SPARE):
                    parts.append("")
                    extra = set()
                extra.add(char)
            parts[-1] += char
        for part in parts:
            self.keymap.make_room(part)
            if any([self.keymap.of_char(char)[1] for char in dict.fromkeys(part)]):
                time.sleep(0.15)  # apps finish with the keys before
                self.upload()
                time.sleep(0.15)  # and read the new keymap
            for char in part:
                (code, modifiers), _ = self.keymap.of_char(char)
                self.tap([code], modifiers, hold=0.004)
                time.sleep(pause)

    def let_go(self):
        """Release every key and button a command left held."""
        for code, modifier in list(self.held.items()):
            self.hold(code, modifier, False)
        for button in list(self.buttons):
            self.button(button, False)


# ---- Picture

class Capture:
    """Copies of the whole screen, as rows of 4-byte pixels (blue first)."""

    def __init__(self, connection):
        self.c = connection
        self.output = connection.bind("wl_output", 1)
        self.shm = connection.bind("wl_shm", 1)
        self.manager = connection.bind("zwlr_screencopy_manager_v1", 3)
        self.buffer = None
        self.size = None

    def prepare(self, form, width, height, stride):
        if self.size == (form, width, height, stride):
            return
        if form not in FORMATS or stride < width * FORMATS[form][3]:
            raise WaylandError(f"the screen comes in pixel format {form:#x}, which isn't read here")
        self.size = (form, width, height, stride)
        fd = os.memfd_create("karchy-agent-screen", os.MFD_CLOEXEC)
        os.ftruncate(fd, stride * height)
        self.pixels = mmap.mmap(fd, stride * height)
        pool = self.c.new()
        self.c.send(self.shm, 0, "ni", pool, stride * height, fds=[fd])
        os.close(fd)
        self.buffer = self.c.new()
        self.c.send(pool, 0, "niiiiu", self.buffer, 0, width, height, stride, form)
        self.c.send(pool, 1)
        self.width, self.height, self.stride, self.form = width, height, stride, form

    def frame(self, damaged=False, timeout=5, cursor=False):
        """Copy the screen; with `damaged`, wait for a change first. Returns
        (time in ms, what changed as [(x, y, w, h)]), or None in time."""
        state = {"damage": []}

        def event(opcode, data):
            if opcode == 0:
                state["buffer"] = struct.unpack("=IIII", data)
            elif opcode == 2:
                high, low, nano = struct.unpack("=III", data)
                state["ready"] = (high << 32 | low) * 1000 + nano / 1e6
            elif opcode == 3:
                state["failed"] = True
            elif opcode == 4:
                state["damage"].append(struct.unpack("=IIII", data))
            elif opcode == 6:
                state["listed"] = True

        frame = self.c.new(event)
        self.c.send(self.manager, 0, "nin", frame, int(cursor), self.output)
        if not self.c.until(lambda: "listed" in state or "failed" in state) or "failed" in state:
            raise WaylandError("the screen could not be copied")
        self.prepare(*state["buffer"])
        self.c.send(frame, 2 if damaged else 0, "n", self.buffer)
        self.c.until(lambda: "ready" in state or "failed" in state, timeout)
        self.c.send(frame, 1)
        if "failed" in state:
            raise WaylandError("the screen could not be copied")
        return (state["ready"], state["damage"]) if "ready" in state else None

    def bytes(self):
        """The picture's rows without padding, 4 bytes a pixel, blue first."""
        blue, green, red, size = FORMATS[self.form]
        row = self.width * size
        if self.stride == row:
            rows = self.pixels[:]
        else:
            rows = b"".join(self.pixels[y * self.stride:y * self.stride + row] for y in range(self.height))
        if (blue, green, red, size) == (0, 1, 2, 4):
            return rows
        pixels = bytearray(b"\xff" * (self.width * self.height * 4))
        pixels[0::4], pixels[1::4], pixels[2::4] = rows[blue::size], rows[green::size], rows[red::size]
        return bytes(pixels)
