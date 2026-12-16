"""What happens on a screen over time, as one sheet of pictures an agent can
look at and a few facts. `recorder` (native/agent-screen) captures every
picture and finds flashes; this runs it, sums up, and makes sheets and videos.

Times are in ms from the action: before it they are negative."""

import json
import os
import re
import shutil
import subprocess
import threading
import time
from pathlib import Path

import picture

HERE = Path(__file__).resolve().parent
MOST_BYTES = 500_000_000
LONGEST = 60            # seconds
PICTURES = 9
PAUSE = 500             # ms without a change worth telling
APART = 500             # ms between two flashes of one place that are one flicker


class RecordingError(OSError):
    pass


def recorder():
    """The program: a checkout's own build, else the package's."""
    for path in (HERE.parents[1] / "native/agent-screen/build/recorder", "/usr/lib/karchy-agent-screen/recorder"):
        if os.access(path, os.X_OK):
            return str(path)
    return None


class Recording:
    """One recording while it is made."""

    def __init__(self, folder, env, seconds):
        self.folder = Path(folder)
        shutil.rmtree(self.folder, ignore_errors=True)
        self.folder.mkdir(parents=True)
        self.marks = []         # (monotonic seconds, the command)
        self.process = subprocess.Popen([recorder(), "record", str(self.folder), str(seconds), str(MOST_BYTES)], env=env, text=True,
                                        stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, cwd="/")
        if self.process.stdout.readline().strip() != "ready":
            raise RecordingError(self.process.communicate()[1].strip() or "the recorder ended")
        # It has nothing to say until the end; reading now keeps a pipe from
        # filling after a minute of it.
        self.said = []
        self.reader = threading.Thread(target=lambda: self.said.append(self.process.stdout.read()), daemon=True)
        self.reader.start()

    def tell(self, line):
        try:
            self.process.stdin.write(line + "\n")
            self.process.stdin.flush()
        except OSError:
            pass                # it has stopped already

    def finish(self):
        """Wait for its end; what it saw."""
        self.reader.join()
        error = self.process.stderr.read()
        if self.process.wait():
            raise RecordingError(error.strip() or "the recorder ended")
        return json.loads(self.said[0])

    def cancel(self):
        self.process.kill()
        self.reader.join()
        self.process.wait()
        shutil.rmtree(self.folder, ignore_errors=True)


def union(boxes):
    if not boxes:
        return None
    left, top = min(b[0] for b in boxes), min(b[1] for b in boxes)
    return [left, top, max(b[0] + b[2] for b in boxes) - left, max(b[1] + b[3] for b in boxes) - top]


def same_place(a, b):
    """Whether two rectangles are mostly one."""
    wide = min(a[0] + a[2], b[0] + b[2]) - max(a[0], b[0])
    high = min(a[1] + a[3], b[1] + b[3]) - max(a[1], b[1])
    return wide > 0 and high > 0 and wide * high * 2 >= max(a[2] * a[3], b[2] * b[3])


def summary(seen, zero, pressed=None):
    """The facts of a recording. `zero` is the action's time in monotonic ms,
    `pressed` where it clicked: what flashes there first is most likely the
    look of a pressed button."""
    changes = [c for c in seen["changes"] if c[5] and not c[6]]
    times = [c[0] - zero for c in changes]
    flashes = []
    for start, end, x, y, w, h, pixels in seen["flashes"]:
        box = [x, y, w, h]
        same = next((f for f in reversed(flashes) if same_place(f["area"], box) and start - zero - f["to"] < APART), None)
        if same:
            # Between two lights it is dark for a moment: that is no third.
            again = start - zero > same["counted"]
            same.update(to=max(same["to"], end - zero), times=same["times"] + again, counted=end - zero if again else same["counted"], area=union([same["area"], box]), pixels=max(same["pixels"], pixels))
        else:
            flashes.append({"from": start - zero, "to": end - zero, "times": 1, "counted": end - zero, "area": box, "pixels": pixels, "pressed": False})
    for flash in flashes:
        x, y, w, h = flash["area"]
        if pressed and flash["times"] == 1 and -20 <= flash["from"] <= 120 and w <= 480 and h <= 160:
            flash["pressed"] = x - 4 <= pressed[0] < x + w + 4 and y - 4 <= pressed[1] < y + h + 4
        del flash["counted"]
        flash["from"], flash["to"] = round(flash["from"]), round(flash["to"])
    after = [t for t in times if t >= 0]
    pause = max(((b - a, a, b) for a, b in zip(after, after[1:])), default=(0, 0, 0))
    return {
        "start": round(seen["start"] - zero), "end": round(seen["end"] - zero), "stopped": seen["stopped"],
        "changes": len(changes), "firstChange": round(after[0]) if after else None, "lastChange": round(times[-1]) if times else None,
        "area": union([c[1:5] for c in changes]), "flashes": flashes,
        "longestPause": [round(pause[1]), round(pause[2])] if pause[0] >= PAUSE else None,
    }


def shown_area(area, size):
    """What of the screen a sheet shows: the part that changed with some of
    what is around it, so small things stay readable; else all of it."""
    width, height = size
    if not area:
        return [0, 0, width, height]
    x, y, w, h = area
    new_w, new_h = min(width, max(w + 48, 320)), min(height, max(h + 48, 180))
    if new_w * new_h > width * height * 0.6:
        return [0, 0, width, height]
    left = min(max(0, x + w // 2 - new_w // 2), width - new_w)
    top = min(max(0, y + h // 2 - new_h // 2), height - new_h)
    return [left, top, new_w, new_h]


def part(facts, start, end):
    """The facts of a part of a recording, for what a sheet of it shows."""
    return [f for f in facts["flashes"] if f["to"] >= start and f["from"] <= end]


def sheet(folder, seen, facts, zero, path, start=None, end=None):
    """Up to nine pictures of start..end with their times, as one."""
    folder = Path(folder)
    start, end = facts["start"] if start is None else start, facts["end"] if end is None else end
    changes = [c for c in seen["changes"] if c[5] and not c[6] and start <= c[0] - zero <= end]
    area = shown_area(union([c[1:5] for c in changes]), seen["size"])
    # The moment of each flash, the largest first.
    number = {round(c[0] - zero): n for n, c in enumerate(seen["changes"], 1)}
    flashes = sorted((f for f in part(facts, start, end) if not f["pressed"]), key=lambda f: -f["pixels"])[:3]
    must = [number[f["from"]] for f in flashes if f["from"] in number]
    done = subprocess.run([recorder(), "pick", str(folder), str(zero + start), str(zero + end), str(PICTURES), *map(str, area), str(folder / "shown"), *map(str, must)],
                          capture_output=True, text=True)
    if done.returncode:
        raise RecordingError(done.stderr.strip())
    files, labels, times = [], [], []
    for n, line in enumerate(done.stdout.splitlines()):
        frame, at = line.split()
        ms = max(round(float(at) - zero), start) if n == 0 else round(float(at) - zero)
        times.append(ms)
        files.append(folder / f"shown-{frame}.ppm")
        labels.append(f"{ms} ms" + ("  flash" if int(frame) in must else ""))
    picture.sheet(files, labels, path, cell=area[2:])
    for file in files:
        file.unlink(missing_ok=True)
    return {"file": str(path), "shows": area, "times": times}


def video(folder, seen, zero, start, end, path, slow=1):
    """Write start..end as .mp4 or .gif."""
    gif = Path(path).suffix.lower() == ".gif"
    rate = 50 if gif else 60
    width, height = seen["size"]
    look = (["-filter_complex", "split[a][b];[a]palettegen=stats_mode=diff[p];[b][p]paletteuse=dither=bayer:bayer_scale=5:diff_mode=rectangle"] if gif else
            ["-c:v", "libx264", "-preset", "veryfast", "-crf", "16", "-pix_fmt", "yuv420p", "-movflags", "+faststart"])
    pictures = subprocess.Popen([recorder(), "raw", str(folder), str(zero + start), str(zero + end), str(1000 / rate / slow)],
                                stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
    done = subprocess.run(["ffmpeg", "-nostdin", "-loglevel", "error", "-y", "-f", "rawvideo", "-pix_fmt", "bgr0", "-video_size", f"{width}x{height}",
                           "-framerate", str(rate), "-i", "-", *look, str(path)], stdin=pictures.stdout, capture_output=True, text=True)
    pictures.stdout.close()
    pictures.wait()
    if done.returncode:
        raise RecordingError(re.sub(r"\s+", " ", done.stderr.strip())[-300:] or "ffmpeg failed")
    return str(path)
