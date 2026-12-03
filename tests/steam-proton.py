#!/usr/bin/env python3
"""karchy-steam-proton (bin/): Steam's default compatibility tool kept in step
with Proton-CachyOS, in a temporary HOME with stand-in tool folders, Steam
and systemd-run; nothing reaches the real Steam or session.

    python3 tests/steam-proton.py [repo]

- Before Steam's first start: config.vdf is made with only the setting, in
  private folders.
- Steam's own Proton, or none chosen, is replaced; another tool the person
  chose stays; the rest of the file survives, keys matched without case.
- Removed: a default naming it is dropped, a game's own tool stays.
- Steam running: nothing is written, a unit waits for Steam to exit, and
  that unit writes it.
- No Steam installed, or a file that isn't VDF: nothing changes.
"""

import contextlib
import importlib.machinery
import importlib.util
import io
import os
import stat
import sys
import tempfile

REPO = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else ".")
failures = 0
passed = 0


def check(name, got, want):
    global failures, passed
    if got == want:
        passed += 1
    else:
        failures += 1
        print(f"FAIL: {name}:\n  got  {got!r}\n  want {want!r}")


loader = importlib.machinery.SourceFileLoader("steam_proton", os.path.join(REPO, "bin", "karchy-steam-proton"))
spec = importlib.util.spec_from_loader("steam_proton", loader)
sp = importlib.util.module_from_spec(spec)
loader.exec_module(sp)

tmp = tempfile.mkdtemp()
home = os.path.join(tmp, "home")
tools = os.path.join(tmp, "compatibilitytools.d")
steam_bin = os.path.join(tmp, "steam")
os.makedirs(home)
os.environ["HOME"] = home
os.environ.pop("XDG_DATA_HOME", None)
sp.TOOL_DIRS = [tools]
sp.STEAM = steam_bin
running = []
sp.steam_pids = lambda: list(running)
calls = []


class Done:
    returncode = 0


def fake_run(args, **kwargs):
    calls.append(args)
    return Done()


sp.subprocess.run = fake_run
config = os.path.join(home, ".local", "share", "Steam", "config", "config.vdf")


def install_tool(on):
    path = os.path.join(tools, sp.TOOL)
    if on:
        os.makedirs(path, exist_ok=True)
        open(os.path.join(path, "compatibilitytool.vdf"), "w").close()
    else:
        with contextlib.suppress(FileNotFoundError):
            os.unlink(os.path.join(path, "compatibilitytool.vdf"))


def install_steam(on):
    if on:
        with open(steam_bin, "w") as f:
            f.write("#!/bin/sh\n")
        os.chmod(steam_bin, 0o755)
    else:
        with contextlib.suppress(FileNotFoundError):
            os.unlink(steam_bin)


def run(*args):
    out = io.StringIO()
    sys.argv = [steam_bin.replace("steam", "karchy-steam-proton"), *args]
    with contextlib.redirect_stdout(out), contextlib.redirect_stderr(out):
        try:
            code = sp.main()
        except ValueError as e:
            code = 1
            print(e)
    return code, out.getvalue().strip()


def mapping():
    with open(config) as f:
        tree = sp.parse(f.read())
    node = tree
    for key in sp.PATH:
        node = sp.child(node, key, create=False)
        if node is None:
            return None
    return {k: sp.value(v, "name") for k, v in node}


def write(text):
    os.makedirs(os.path.dirname(config), exist_ok=True)
    with open(config, "w") as f:
        f.write(text)


def read():
    with open(config) as f:
        return f.read()


STEAM_FILE = '''"InstallConfigStore"
{
	"Software"
	{
		"valve"
		{
			"steam"
			{
				"AutoUpdateWindowEnabled"		"0"
				"BaseInstallFolder_1"		"/home/a \\"quoted\\" path\\\\x"
				%s
				"ShaderCacheManager"
				{
					"HasCurrentBucket"		"1"
				}
			}
		}
	}
	"Music"
	{
		"CrawlSteamInstallFolders"		"1"
	}
}
'''


def mapping_block(default, game=None):
    rows = []
    if default:
        rows.append(f'"0"\n{{\n"name"\t\t"{default}"\n"config"\t\t""\n"priority"\t\t"75"\n}}')
    if game:
        rows.append(f'"440"\n{{\n"name"\t\t"{game}"\n"config"\t\t""\n"priority"\t\t"250"\n}}')
    return '"CompatToolMapping"\n{\n' + "\n".join(rows) + "\n}"


# No Steam: nothing is written, whatever is installed.
install_tool(True)
install_steam(False)
check("no Steam: exit", run("sync"), (0, ""))
check("no Steam: no file", os.path.exists(config), False)

# Before Steam's first start: the file with only the setting, private.
install_steam(True)
check("first start: message", run("sync"), (0, "Steam runs Windows games with Proton-CachyOS."))
check("first start: default", mapping(), {"0": sp.TOOL})
steam_root = os.path.join(home, ".local", "share", "Steam")
check("first start: Steam folder private", stat.S_IMODE(os.stat(steam_root).st_mode), 0o700)
check("first start: config folder private", stat.S_IMODE(os.stat(os.path.dirname(config)).st_mode), 0o700)
check("already set: nothing said", run("sync"), (0, ""))

# Steam's own file, no default chosen: set, and the rest kept.
write(STEAM_FILE % "")
before = sp.parse(read())
check("Steam's file, no mapping", run("sync")[1], "Steam runs Windows games with Proton-CachyOS.")
after = sp.parse(read())
check("Steam's file: one CompatToolMapping, under lowercase keys",
      [k for k, _ in sp.child(sp.child(sp.child(after, "InstallConfigStore", False), "Software", False), "valve", False)], ["steam"])
check("Steam's file: default", mapping(), {"0": sp.TOOL})
steam_node = sp.child(sp.child(sp.child(sp.child(after, "InstallConfigStore", False), "Software", False), "Valve", False), "Steam", False)
check("Steam's file: escaped value read back", sp.value(steam_node, "BaseInstallFolder_1"), '/home/a "quoted" path\\x')
check("Steam's file: other sections kept", sp.child(sp.child(after, "InstallConfigStore", False), "Music", False),
      sp.child(sp.child(before, "InstallConfigStore", False), "Music", False))
check("Steam's file: other keys kept", [k for k, _ in steam_node],
      ["AutoUpdateWindowEnabled", "BaseInstallFolder_1", "ShaderCacheManager", "CompatToolMapping"])

# Valve's Proton chosen: replaced; a game's own tool stays.
write(STEAM_FILE % mapping_block("proton_experimental", "proton_9"))
os.chmod(config, 0o755)
check("Valve's Proton replaced", run("sync")[1], "Steam runs Windows games with Proton-CachyOS.")
check("Valve's Proton replaced: mapping", mapping(), {"0": sp.TOOL, "440": "proton_9"})
check("file mode kept", stat.S_IMODE(os.stat(config).st_mode), 0o755)

# Another tool the person chose: kept, file untouched.
write(STEAM_FILE % mapping_block("GE-Proton10-25"))
text = read()
check("own choice kept: message", run("sync")[1],
      "Steam keeps the compatibility tool you chose; Proton-CachyOS is in its list (Settings › Compatibility).")
check("own choice kept: file unchanged", read(), text)

# Removed: a default naming it is dropped, a game's own tool stays.
install_tool(False)
write(STEAM_FILE % mapping_block(sp.TOOL, "proton_9"))
check("removed: message", run("sync")[1], "Steam runs Windows games with its own Proton again.")
check("removed: mapping", mapping(), {"440": "proton_9"})
write(STEAM_FILE % mapping_block("GE-Proton10-25"))
text = read()
check("removed, another default: nothing said", run("sync"), (0, ""))
check("removed, another default: file unchanged", read(), text)
write(STEAM_FILE % "")
text = read()
check("removed, no mapping: file unchanged", (run("sync"), read()), ((0, ""), text))

# Steam running: a unit waits for it; nothing is written now.
install_tool(True)
write(STEAM_FILE % mapping_block("proton_experimental"))
text = read()
running[:] = [4242]
calls.clear()
check("Steam running: message", run("sync")[1], "Steam runs Windows games with Proton-CachyOS from its next start.")
check("Steam running: file unchanged", read(), text)
check("Steam running: the unit", [c[:2] for c in calls], [["systemctl", "--user"], ["systemd-run", "--user"]])
check("Steam running: the unit's command", calls[-1][-1], "__after-steam")
running[:] = []
check("after Steam exits: the unit writes it", (run("__after-steam"), mapping()), ((0, ""), {"0": sp.TOOL}))

# Not VDF: nothing changes.
write('"InstallConfigStore"\n{\n\t"Software"\n\t{\n')
text = read()
code, out = run("sync")
check("broken file: refused", code, 1)
check("broken file: unchanged", read(), text)

check("usage", run("bogus")[0], 2)

print(f"{passed} passed, {failures} failed")
sys.exit(1 if failures else 0)
