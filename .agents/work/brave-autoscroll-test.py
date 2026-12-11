#!/usr/bin/env python3
# Drives a throwaway headless Brave (its own temporary profile, so a running
# Brave is untouched) over the DevTools pipe and reports what a middle click
# does on a plain page, a link and a text field, without and with the
# MiddleClickAutoscroll blink feature. BRAVE=<path to the brave binary> tests
# another build, such as one extracted from a downloaded package.
import json, os, shutil, subprocess, sys, tempfile, time, select

BRAVE = os.environ.get("BRAVE", "/opt/brave-origin-bin/brave")
HERE = tempfile.mkdtemp(prefix="brave-autoscroll-")
PAGE = os.path.join(HERE, "autoscroll_page.html")

with open(PAGE, "w") as f:
    f.write("""<!doctype html><html><body style="margin:0;height:6000px;font:16px sans-serif">
<a id=link href="about:blank#x" style="position:absolute;left:50px;top:100px;display:block;width:200px;height:40px;background:#cdf">link</a>
<textarea id=ta style="position:absolute;left:500px;top:100px;width:300px;height:150px">editable</textarea>
<p style="position:absolute;top:400px;left:50px">plain text area</p>
</body></html>""")


class CDP:
    def __init__(self, flags):
        r1, w1 = os.pipe()  # parent -> brave fd 3
        r2, w2 = os.pipe()  # brave fd 4 -> parent
        self.prof = tempfile.mkdtemp(dir=HERE, prefix="prof-")

        def pre():
            os.dup2(r1, 3)
            os.dup2(w2, 4)

        args = [BRAVE, "--headless=new", "--remote-debugging-pipe", "--no-first-run",
                "--no-default-browser-check", f"--user-data-dir={self.prof}",
                "--window-size=1000,800", *flags, "about:blank"]
        self.p = subprocess.Popen(args, pass_fds=(r1, w2, 3, 4), preexec_fn=pre,
                                  stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        os.close(r1)
        os.close(w2)
        self.w, self.r = w1, r2
        self.buf = b""
        self.id = 0
        self.events = []

    def _read(self, timeout):
        rl, _, _ = select.select([self.r], [], [], timeout)
        if not rl:
            return False
        chunk = os.read(self.r, 1 << 20)
        if not chunk:
            raise RuntimeError("brave closed the pipe")
        self.buf += chunk
        return True

    def call(self, method, params=None, session=None, timeout=15):
        self.id += 1
        msg = {"id": self.id, "method": method, "params": params or {}}
        if session:
            msg["sessionId"] = session
        os.write(self.w, json.dumps(msg).encode() + b"\0")
        end = time.time() + timeout
        while time.time() < end:
            while b"\0" in self.buf:
                raw, self.buf = self.buf.split(b"\0", 1)
                m = json.loads(raw)
                if m.get("id") == self.id:
                    if "error" in m:
                        raise RuntimeError(f"{method}: {m['error']}")
                    return m.get("result", {})
                if "method" in m:
                    self.events.append(m)
            self._read(0.2)
        raise TimeoutError(method)

    def close(self):
        self.p.kill()
        self.p.wait()


def run(flags):
    c = CDP(flags)
    try:
        c.call("Target.setDiscoverTargets", {"discover": True})
        tid = c.call("Target.createTarget", {"url": "file://" + PAGE})["targetId"]
        s = c.call("Target.attachToTarget", {"targetId": tid, "flatten": True})["sessionId"]
        for _ in range(50):
            if c.call("Runtime.evaluate", {"expression": "document.readyState"}, session=s)["result"]["value"] == "complete":
                break
            time.sleep(0.1)
        time.sleep(0.5)

        def ev(expr):
            return c.call("Runtime.evaluate", {"expression": expr, "returnByValue": True}, session=s)["result"].get("value")

        def mouse(kind, x, y, button="none", buttons=0):
            c.call("Input.dispatchMouseEvent", {"type": kind, "x": x, "y": y, "button": button,
                                                "buttons": buttons, "clickCount": 1 if button != "none" else 0}, session=s)

        def reset():
            # A middle click away from everything stops any autoscroll still running.
            ev("window.scrollTo(0,0)")
            mouse("mouseMoved", 900, 700)
            time.sleep(0.2)

        def page_count():
            return sum(1 for t in c.call("Target.getTargets")["targetInfos"] if t["type"] == "page")

        out = {}

        # 1. Click (press and release) on plain page, then move the mouse down.
        reset()
        mouse("mouseMoved", 400, 450)
        mouse("mousePressed", 400, 450, "middle", 4)
        mouse("mouseReleased", 400, 450, "middle", 0)
        for y in range(460, 620, 20):
            mouse("mouseMoved", 400, y)
            time.sleep(0.05)
        time.sleep(1.0)
        a = ev("scrollY")
        time.sleep(0.5)
        b = ev("scrollY")
        # second middle click ends it
        mouse("mousePressed", 400, 600, "middle", 4)
        mouse("mouseReleased", 400, 600, "middle", 0)
        time.sleep(0.3)
        cstop = ev("scrollY")
        time.sleep(0.5)
        dstop = ev("scrollY")
        out["plain click, move down"] = f"scrollY {a} -> {b} (still moving: {b != a}); after 2nd click {cstop} -> {dstop} (stopped: {cstop == dstop})"

        # 2. Hold the middle button and drag down, then release.
        ev("window.scrollTo(0,0)")
        time.sleep(0.3)
        mouse("mouseMoved", 400, 450)
        mouse("mousePressed", 400, 450, "middle", 4)
        for y in range(460, 620, 20):
            mouse("mouseMoved", 400, y, "middle", 4)
            time.sleep(0.05)
        time.sleep(1.0)
        held = ev("scrollY")
        mouse("mouseReleased", 400, 600, "middle", 0)
        time.sleep(0.3)
        r1 = ev("scrollY")
        time.sleep(0.5)
        r2 = ev("scrollY")
        out["hold and drag down"] = f"scrollY while held {held}; after release {r1} -> {r2} (stopped: {r1 == r2})"

        # 3. Middle click on a link.
        reset()
        before = page_count()
        mouse("mouseMoved", 150, 120)
        mouse("mousePressed", 150, 120, "middle", 4)
        mouse("mouseReleased", 150, 120, "middle", 0)
        for y in range(130, 330, 25):
            mouse("mouseMoved", 150, y)
            time.sleep(0.05)
        time.sleep(1.0)
        after = page_count()
        out["link"] = f"pages {before} -> {after} (new tab: {after > before}); scrollY {ev('scrollY')}"

        # 4. Middle click in the text field.
        reset()
        mouse("mouseMoved", 650, 170)
        mouse("mousePressed", 650, 170, "middle", 4)
        mouse("mouseReleased", 650, 170, "middle", 0)
        for y in range(180, 400, 25):
            mouse("mouseMoved", 650, y)
            time.sleep(0.05)
        time.sleep(1.0)
        out["text field"] = f"scrollY {ev('scrollY')}; focused {ev('document.activeElement.id')}"
        return out
    finally:
        c.close()


if __name__ == "__main__":
    print("Brave:", subprocess.run([BRAVE, "--version"], capture_output=True, text=True).stdout.strip())
    for label, flags in [("without flag", []), ("with flag", ["--enable-blink-features=MiddleClickAutoscroll"])]:
        print(f"\n== {label}")
        for k, v in run(flags).items():
            print(f"  {k}: {v}")
    shutil.rmtree(HERE, ignore_errors=True)
