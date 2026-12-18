"""What an agent can click on its screen, as a numbered list, and where each
thing really is.

The list comes from the programs (reader.py). Most say exactly where a thing
is. GTK 4 leaves out the padding around it, and menus are drawn on surfaces
of their own, so for those the place is measured: the item's name is looked
for in the picture, and things that share a parent share the difference. Text
in the picture that no program tells of (a Qt menu, a Java window) is listed
too. A place that can't be measured is said to be unsure, and not clicked.
"""

import difflib
import json
import re
import subprocess
import threading
import time
import unicodedata
from pathlib import Path

HERE = Path(__file__).resolve().parent
NEAR = 44              # how far GTK 4's places are off, at most
SCALE = 2
SHORTCUT = re.compile(r"\s+(?:(?:Ctrl|Alt|Shift|Super|Meta)\b.*|F\d{1,2})$")


class ReaderError(OSError):
    pass


class Reader:
    """The reading process, started when first asked, again when it hangs."""

    def __init__(self, env, python, log):
        self.env, self.python, self.log = env, python, log
        self.process = None

    def ask(self, request, seconds=12):
        if self.process is None or self.process.poll() is not None:
            with open(self.log, "ab") as log:
                self.process = subprocess.Popen([self.python, str(HERE / "reader.py")], env=self.env, stdin=subprocess.PIPE,
                                                stdout=subprocess.PIPE, stderr=log, text=True, cwd="/")
        stopper = threading.Timer(seconds, self.process.kill)
        stopper.start()
        try:
            self.process.stdin.write(json.dumps(request) + "\n")
            self.process.stdin.flush()
            line = self.process.stdout.readline()
        except OSError:
            line = ""
        finally:
            stopper.cancel()
        if not line:
            self.process.kill()
            self.process.wait()
            self.process = None
            raise ReaderError("a program on the screen doesn't say what is in its window")
        reply = json.loads(line)
        if "error" in reply:
            raise ReaderError(reply["error"])
        return reply


# ---- Words in the picture

def plain(text):
    text = unicodedata.normalize("NFKC", text).lower()
    return "".join(c for c in text if c.isalnum() or c in "+-×÷=%")


def read_words(pixels, width, height, blocks=False):
    """The lines of text in a picture: [[(word, x, y, width, height, how sure)]]. It
    looks for scattered words, or for blocks of text. A word it is unsure of is
    good enough to find a name by, not to be listed."""
    from picture import magick, raw
    grey = magick(*raw(width, height), "-colorspace", "gray", "-resize", f"{SCALE * 100}%", "-unsharp", "0x2", "pgm:-", data=pixels)
    done = subprocess.run(["tesseract", "-", "-", "--psm", "6" if blocks else "11", "tsv"], input=grey, capture_output=True)
    lines = {}
    for row in done.stdout.decode(errors="replace").splitlines()[1:]:
        cells = row.split("\t")
        if len(cells) == 12 and float(cells[10]) >= 0 and plain(cells[11]):
            lines.setdefault(tuple(cells[1:5]), []).append((cells[11], *(int(c) // SCALE for c in cells[6:10]), float(cells[10])))
    return list(lines.values())


def matches(name, lines):
    """Where a name is in the picture: [(likeness, x, y, width, height)]."""
    wanted = plain(name)
    if not wanted:
        return []
    least = 1.0 if len(wanted) <= 3 else 0.86 if len(wanted) < 8 else 0.8
    found = []
    for line in lines:
        words = [plain(w[0]) for w in line]
        for i in range(len(line)):
            joined = ""
            for j in range(i, min(len(line), i + 14)):
                joined += words[j]
                if len(joined) > len(wanted) * 1.3 + 1:
                    break
                if len(joined) < len(wanted) * 0.7:
                    continue
                likeness = 1.0 if joined == wanted else difflib.SequenceMatcher(None, joined, wanted, autojunk=False).ratio()
                if likeness >= least:
                    part = line[i:j + 1]
                    left, top = min(w[1] for w in part), min(w[2] for w in part)
                    right, bottom = max(w[1] + w[3] for w in part), max(w[2] + w[4] for w in part)
                    found.append((likeness, left, top, right - left, bottom - top))
    found.sort(reverse=True)
    best = []
    for f in found:
        if not any(overlaps(f[1:], b[1:]) for b in best):
            best.append(f)
    return best


def overlaps(a, b):
    return a[0] < b[0] + b[2] and b[0] < a[0] + a[2] and a[1] < b[1] + b[3] and b[1] < a[1] + a[3]


def overlap(a, b):
    x, y = max(a[0], b[0]), max(a[1], b[1])
    return [x, y, min(a[0] + a[2], b[0] + b[2]) - x, min(a[1] + a[3], b[1] + b[3]) - y]


def inside(point, box, margin=0):
    return box[0] - margin <= point[0] < box[0] + box[2] + margin and box[1] - margin <= point[1] < box[1] + box[3] + margin


def middle(box):
    return box[0] + box[2] // 2, box[1] + box[3] // 2


# ---- Places

def pair(tops, windows):
    """Which of sway's windows each window a program tells of is. A window
    that can't be told from another of its program gets none."""
    pairs, taken = {}, set()
    for window in windows:
        options = [t for t in tops if t["pid"] == window["pid"] and tuple(t["key"]) not in taken and t["box"]]
        if not options:
            continue

        def unlike(top):
            return (top["title"] != window["title"], bool(window["focused"]) != top["active"],
                    abs(top["box"][2] - window["width"]) + abs(top["box"][3] - window["height"]))
        options.sort(key=unlike)
        if len(options) > 1 and unlike(options[0]) == unlike(options[1]):
            continue
        pairs[window["id"]] = options[0]
        taken.add(tuple(options[0]["key"]))
    return pairs


def place(items, top, window, lines):
    """Put each item of one window on the screen: "box" in its pixels, and
    "sure" where that is known. lines may be None: nothing is measured."""
    larger = enlarged(top["box"], window)
    if larger:
        # Chromium counts its pages in the screen's pixels, and all else in its own.
        own = [i for i in items if not (top["toolkit"] == "Chromium" and i.get("page"))]
        for box in [top["box"], *(i[part] for i in own for part in ("box", "seen") if i[part] is not None)]:
            box[:] = [round(n * larger) for n in box]
    margin = [(top["box"][2] - window["width"]) / 2, (top["box"][3] - window["height"]) / 2]
    x, y = window["x"] - top["box"][0] - round(margin[0]), window["y"] - top["box"][1] - round(margin[1])
    exact = top["toolkit"] != "GTK" and all(-2 <= m <= 60 for m in margin)
    for item in items:
        if item["box"] is None:
            item["sure"] = False
            continue
        for part in ("box", "seen"):
            if item[part]:
                item[part] = [item[part][0] + x, item[part][1] + y, item[part][2], item[part][3]]
        thin = 0 if item["role"] == "splitter" else 1
        item["sure"] = exact and not floats(item, top) and item["box"][2] > thin and item["box"][3] > thin
    if lines is not None:
        regroup([i for i in items if not i["sure"]], top, lines, [i["box"] for i in items if i["sure"]], window)


def enlarged(box, window):
    """How much larger a program draws than it counts, or None. Its own box may
    have a shadow's margin, the same on every side."""
    if window["width"] < box[2] * 1.05 or abs(box[2] - box[3]) < 80:
        return None
    larger = (window["width"] - window["height"]) / (box[2] - box[3])
    if abs(larger - round(larger * 20) / 20) < 0.01:
        larger = round(larger * 20) / 20
    margins = [(box[2] - window["width"] / larger) / 2, (box[3] - window["height"] / larger) / 2] if 1.05 <= larger < 5 else [99]
    return larger if all(-2 <= m <= 40 for m in margins) and abs(margins[0] - margins[1]) < 3 else None


def floats(item, top):
    """Whether an item is in something drawn over the window, or beside it."""
    return item["within"] is not None and (item["within"][0] not in ("dialog", "alert") or top["toolkit"] == "Qt")


def regroup(items, top, lines, elsewhere, window):
    """Measure the items whose place isn't known, those of one parent together."""
    groups = {}
    for item in items:
        if item["box"]:
            loose = floats(item, top)
            groups.setdefault((loose, *(item["within"][1:] if loose else item["parent"] or ())), []).append(item)
    for (loose, *_), group in groups.items():
        measure(group, lines, loose, elsewhere, window)


def measure(group, lines, floats, elsewhere, window):
    """Find the items of one parent in the picture. They are all off by the
    same, so a name that is there twice is the one that fits the others."""
    for item in group:
        item["told"] = list(item["box"])
    options = []
    area = (window["x"], window["y"], window["width"], window["height"])
    for item in group:
        for name in dict.fromkeys((item["written"], item["name"], SHORTCUT.sub("", item["name"]), item["name"].split(". ")[0])):
            found = matches(name, lines)
            if found:
                break
        for likeness, *box in found:
            if floats:
                near = not any(inside(middle(box), other) for other in elsewhere) or len(found) == 1
            else:
                near = inside(middle(box), item["box"], NEAR) and inside(middle(box), area)
            if near:
                options.append((item, box, middle(box)[1] - middle(item["box"])[1], likeness))
    if not options:
        return
    votes = {dy: len({id(i) for i, _, other, _ in options if abs(other - dy) <= 3}) for _, _, dy, _ in options}
    most = max(votes.values())
    likely = [dy for dy, count in votes.items() if count == most]
    if max(likely) - min(likely) > 6:
        if floats or len(group) > 1 and most > 1:
            return  # two answers as good as each other
        likely = [min(likely, key=abs)]
        if sum(abs(dy) <= abs(likely[0]) + 12 for dy in votes) > 1:
            return
    shift = sorted(likely)[len(likely) // 2]
    fitting = [(i, box) for i, box, dy, _ in options if abs(dy - shift) <= 4]
    measured = {}
    for item, box in fitting:
        here = measured.get(id(item))
        if here and not overlaps(here[1], box):
            # The same name twice in one row: the one that is nearer.
            across = [abs(middle(b)[0] - middle(item["box"])[0]) for b in (here[1], box)]
            if abs(across[0] - across[1]) < 12:
                continue
            box = here[1] if across[0] < across[1] else box
        measured[id(item)] = (item, box)
    for item, box in measured.values():
        item.update(box=list(box), sure=True, measured=True)
    if len(measured) < 2:
        return
    was = {id(i): i for i in group}
    centres = [middle(box)[0] - middle(i["told"])[0] for i, box in measured.values()]
    widths = {box[2] for _, box in measured.values()}
    lefts = [box[0] for _, box in measured.values()]
    for item in was.values():
        if id(item) in measured:
            continue
        left, top, width, height = item["box"]
        if max(centres) - min(centres) <= 4 and len(widths) > 1:
            item["box"] = [left + sorted(centres)[len(centres) // 2], top + shift, width, height]
        elif max(lefts) - min(lefts) <= 4:
            item["box"] = [lefts[0], top + shift, 20, height]
        else:
            continue
        item.update(sure=True, measured=True)


# ---- The list

def latin(text):
    """Whether the words in the picture can be read: only Latin letters are."""
    letters = [c for c in text if c.isalpha()]
    return sum("LATIN" in unicodedata.name(c, "") for c in letters) >= len(letters) * 0.6


def collect(screen, windows, words=True):
    """Every item of these windows, with the text no program tells of."""
    from keeper import HEIGHT, WIDTH
    lines, said, pixels = None, {}, None

    def look():
        said["lines"] = read_words(pixels, WIDTH, HEIGHT)
    thread = None
    if words:
        screen.capture.frame()
        pixels = bytes(screen.capture.bytes())
        thread = threading.Thread(target=look)
        thread.start()
    try:
        answer = screen.reader.ask({"pids": sorted({w["pid"] for w in windows}), "text": True})
    except ReaderError as error:
        answer = {"windows": [], "partial": True, "error": str(error)}
    if thread:
        thread.join()
        lines = said.get("lines", [])
    pairs = pair(answer["windows"], windows)
    found = []
    for order, window in enumerate(windows):
        top = pairs.get(window["id"])
        own = []
        if top:
            # What else this program draws without a window of its own.
            loose = [t for t in answer["windows"] if t["pid"] == window["pid"] and t not in pairs.values() and t["box"]
                     and t["role"] in ("window", "menu", "popup menu", "tool tip")] if window["focused"] else []
            own = top["items"] + [dict(i, within=["window", *t["key"]]) for t in loose for i in t["items"]]
            for item in own:
                item["window"], item["toolkit"], item["source"] = window["id"], top["toolkit"], "app"
            place(own, top, window, lines)
            if lines is not None and any(not i["sure"] and i["name"] and i["role"] != "text" and len(plain(i["name"])) > 2 for i in own):
                # Not every name was found. Read the picture the other way.
                if "blocks" not in said:
                    said["blocks"] = read_words(pixels, WIDTH, HEIGHT, blocks=True)
                again = [i for i in own if not i["sure"]]
                regroup(again, top, said["blocks"], [i["box"] for i in own if i["sure"] and not i.get("measured")], window)
        found += own
        if lines is not None and latin("".join(i["name"] for i in own)):
            more = []
            if not top:
                # Only the picture tells of this window, so it is read both ways.
                if "blocks" not in said:
                    said["blocks"] = read_words(pixels, WIDTH, HEIGHT, blocks=True)
                more = [b for b in said["blocks"] if not any(overlaps(w[1:5], v[1:5]) for w in b for line in lines for v in line)]
            found += untold(own, window, windows[:order], lines + more, top and top["toolkit"])
    # A GTK 4 dialog is drawn in its window and takes every click meant for it.
    under = {i["window"] for i in found if i["toolkit"] == "GTK" and i["within"] and i["within"][0] in ("dialog", "alert")}
    for item in found:
        item["covered"] = (item.get("covered") or hidden_by(item, windows) is not None
                           or item["source"] == "app" and item["window"] in under and not (item["within"] and item["within"][0] in ("dialog", "alert")))
        if item["sure"] and (not inside(middle(item["box"]), (0, 0, WIDTH, HEIGHT)) or
                             pixels and item["source"] == "app" and item["toolkit"] == "Qt" and item["name"] and item["role"] not in ("field", "cell", "text")
                             and blank(item["box"], pixels, WIDTH, HEIGHT)):
            item["clipped"] = True
    qt_menus(found)
    return found, answer["partial"], answer.get("error")


def hidden_by(item, windows):
    """The window in front of an item's middle, if one is. windows has the
    one used last first, and a dialog is in front of any main window."""
    own = next(w for w in windows if w["id"] == item["window"])
    if not item["box"]:
        return None
    for other in windows:
        if other["id"] == own["id"]:
            if own["kind"] == "dialog":
                return None
            continue
        if other["kind"] == "dialog" and inside(middle(item["box"]), (other["x"], other["y"], other["width"], other["height"])):
            return other
    return None


def blank(box, pixels, width, height):
    """Whether nothing is drawn across an item's middle. Qt Quick doesn't tell which rows of a
    list are scrolled away: they are where it says, and not to be seen."""
    left, top, across, down = overlap((box[0], middle(box)[1] - 2, box[2], 5), (0, 0, width, height))
    rows = [pixels[(y * width + left) * 4:(y * width + left + across) * 4] for y in range(top, top + down)]
    return bool(rows) and rows[0] == rows[0][:4] * across and all(row == rows[0] for row in rows)


def untold(items, window, above, lines, told):
    """Lines of text in a window that its program says nothing about."""
    found = []
    area = (window["x"], window["y"], window["width"], window["height"])
    names = [plain(f"{i['name']} {i['value']}") for i in items]
    everything = "".join(names)
    writing = [i["box"] for i in items if i["role"] in ("field", "terminal", "cell") and i["box"] and i["sure"]
               and (i["value"] or i["box"][3] > 60)]
    for line in ([w for w in line if w[5] > 25] for line in lines):
        if not line:
            continue
        # Words far apart on one line are separate things.
        parts = [[line[0]]]
        for word in line[1:]:
            last = parts[-1][-1]
            parts[-1].append(word) if word[1] - last[1] - last[3] < max(10, word[4]) else parts.append([word])
        for part in parts:
            text = " ".join(w[0] for w in part)
            left, top = min(w[1] for w in part), min(w[2] for w in part)
            box = [left, top, max(w[1] + w[3] for w in part) - left, max(w[2] + w[4] for w in part) - top]
            short = plain(text)
            if len(short) < 2 or not any(c.isalpha() for c in short) or not inside(middle(box), area):
                continue
            if any(inside(middle(box), (w["x"], w["y"], w["width"], w["height"])) for w in above if w["kind"] == "dialog"):
                continue
            if told and told != "Qt" and any(i["sure"] and i["role"] != "text" and i["box"][3] < 60 and inside(middle(box), i["box"]) for i in items):
                continue  # the item's own words, misread, or its icon
            if told and (short in everything or any(inside(middle(box), w) for w in writing)
                         or any(n and difflib.SequenceMatcher(None, short, n, autojunk=False).ratio() > 0.7 for n in names if abs(len(n) - len(short)) < 8)):
                continue
            found.append({"key": None, "role": "text", "name": text, "states": [], "value": "", "box": box, "seen": box, "sure": True, "clipped": False,
                          "window": window["id"], "toolkit": "", "doubt": min(w[5] for w in part) < 60, "source": "picture", "within": None, "parent": None})
    return found


def qt_menus(items):
    """Qt tells nothing of an open menu. Entries of one, seen over an item,
    mean the menu covers it: two lines or more that start at the same place
    and say something else than the item does."""
    lines = [i for i in items if i["source"] == "picture" and not i["doubt"]]
    entries = [a for a in lines if any(a is not b and a["window"] == b["window"] and abs(a["box"][0] - b["box"][0]) <= 4
                                       and 10 < abs(a["box"][1] - b["box"][1]) < 60 for b in lines)]
    for item in items:
        if item["source"] == "app" and item["toolkit"] == "Qt" and item["role"] != "text" and item["box"] and item["box"][3] < 60:
            said = plain(f"{item['name']} {item['value']}")
            if any(e["window"] == item["window"] and inside(middle(e["box"]), item["box"]) and plain(e["name"]) not in said for e in entries):
                item["covered"] = True


def hidden(item):
    """Why an item can't be seen, or None."""
    return "covered" if item["covered"] else "scrolled" if item["clipped"] else None
