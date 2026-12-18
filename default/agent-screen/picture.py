"""Pictures of an agent's screen: lossless WebP at full size, so text stays
sharp and a pixel in the picture is a pixel to click."""

import subprocess
import time
from pathlib import Path

LOSSLESS = ["-define", "webp:lossless=true", "-define", "webp:method=3"]


class PictureError(OSError):
    pass


def magick(*args, data=None):
    done = subprocess.run(["magick", *map(str, args)], input=data, capture_output=True)
    if done.returncode:
        raise PictureError(done.stderr.decode(errors="replace").strip() or "magick failed")
    return done.stdout


def raw(width, height):
    return ["-size", f"{width}x{height}", "-depth", "8", "bgra:-", "-alpha", "off"]


def save(pixels, width, height, path, *changes):
    """Write BGRX pixels as a picture; the name's ending says which kind."""
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    magick(*raw(width, height), *changes, *(LOSSLESS if path.suffix.lower() == ".webp" else []), path, data=pixels)
    return path


def next_path(screen, ending="webp"):
    folder = screen.files / "pictures"
    return folder / f"{time.strftime('%H%M%S')}-{time.time_ns() // 1_000_000 % 1000:03d}.{ending}"


def changed(before, after, width, height):
    """Where two pictures of the screen differ, as (x, y, width, height), or None."""
    row = width * 4
    rows = [y for y in range(height) if before[y * row:(y + 1) * row] != after[y * row:(y + 1) * row]]
    if not rows:
        return None
    left, right = width, 0
    for y in rows:
        # The differing bits as one number: its lowest and highest set bits are
        # the first and last pixel that differ.
        bits = int.from_bytes(before[y * row:(y + 1) * row], "little") ^ int.from_bytes(after[y * row:(y + 1) * row], "little")
        left, right = min(left, ((bits & -bits).bit_length() - 1) // 32), max(right, (bits.bit_length() - 1) // 32)
    return left, rows[0], right - left + 1, rows[-1] - rows[0] + 1


def clip(x, y, width, height, screen_width, screen_height):
    left, top = max(0, x), max(0, y)
    return left, top, min(screen_width, x + width) - left, min(screen_height, y + height) - top


def screenshot(screen, request):
    from keeper import HEIGHT, WIDTH, Refused
    target = request.get("file")
    path = Path(target) if target else next_path(screen)
    if request.get("last"):
        return last(screen, request["last"], path)
    if request.get("all"):
        return every(screen, path)
    screen.capture.frame(cursor=bool(request.get("cursor")))
    area = (0, 0, WIDTH, HEIGHT)
    if request.get("window") is not None:
        window = screen.window(request["window"])
        if not window["visible"]:
            screen.sway.command(f"[con_id={window['id']}] focus")
            time.sleep(0.3)
            screen.capture.frame()
            window = screen.window(str(window["id"]))
        area = clip(window["x"], window["y"], window["width"], window["height"], WIDTH, HEIGHT)
    elif request.get("around"):
        x, y = request["around"]
        area = clip(x - 240, y - 135, 480, 270, WIDTH, HEIGHT)
    if area[2] <= 0 or area[3] <= 0:
        raise Refused("agentScreen.nothingToShow")
    changes = []
    if area != (0, 0, WIDTH, HEIGHT):
        changes += ["-crop", f"{area[2]}x{area[3]}+{area[0]}+{area[1]}", "+repage"]
    if request.get("small"):
        changes += ["-resize", "50%"]
    pixels = screen.capture.bytes()
    save(pixels, WIDTH, HEIGHT, path, *changes)
    if area == (0, 0, WIDTH, HEIGHT) and not request.get("small"):
        screen.shots = (getattr(screen, "shots", []) + [str(path)])[-12:]
    return {"file": str(path), "area": area, "windows": [screen.shown(w) for w in screen.sway.windows()]}


def last(screen, count, path):
    from keeper import Refused
    shots = [s for s in getattr(screen, "shots", [])[-count:] if Path(s).exists()]
    if not shots:
        raise Refused("agentScreen.noPictures", screen.name)
    sheet(shots, [f"{n}  {Path(s).name}" for n, s in enumerate(shots, 1)], path)
    return {"file": str(path), "pictures": shots}


def every(screen, path):
    """Each window, also the ones behind others, in one labelled picture."""
    from keeper import Refused
    windows = screen.sway.windows()
    if not windows:
        raise Refused("agentScreen.noWindows", screen.name)
    shots, labels = [], []
    folder = screen.files / "tmp"
    for n, window in enumerate(windows[:12]):
        file = folder / f".window-{n}.ppm"
        done = subprocess.run(["grim", "-t", "ppm", "-T", window["toplevel"] or "", str(file)], env=screen.env, capture_output=True, text=True)
        if done.returncode:
            raise PictureError(done.stderr.strip())
        shots.append(file)
        labels.append(f"{window['id']}  {window['app']}  {window['title']}"[:90])
    sheet(shots, labels, path)
    for file in shots:
        file.unlink(missing_ok=True)
    return {"file": str(path), "windows": [screen.shown(w) for w in windows]}


def sheet(files, labels, path, columns=None, cell=(1280, 720)):
    """Pictures side by side, each under its label, none larger than `cell`."""
    columns = columns or (1 if len(files) == 1 else 2 if len(files) <= 4 else 3)
    parts = []
    for file, label in zip(files, labels):
        parts += ["-label", label.replace("\\", "\\\\").replace("%", "%%").replace("@", "\\@", 1 if label.startswith("@") else 0), str(file)]
    magick("montage", "-background", "#202020", "-fill", "white", "-font", font(), "-pointsize", "15", *parts, "-tile", f"{columns}x",
           "-geometry", f"{min(1920 // columns, cell[0])}x{min(1080 // columns, cell[1])}>+6+6", *(LOSSLESS if str(path).endswith(".webp") else []), path)
    return path


_font = None


def font():
    global _font
    if _font is None:
        done = subprocess.run(["fc-match", "-f", "%{file}", "sans"], capture_output=True, text=True)
        _font = done.stdout or "DejaVu-Sans"
    return _font
