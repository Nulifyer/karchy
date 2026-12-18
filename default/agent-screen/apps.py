"""How a program is started on an agent's screen: with an environment that
knows this screen only, and, where a program hands its window to a copy that
is already open, with a profile of its own."""

import json
import os
import re
import shlex
import shutil
from pathlib import Path

# From the person's desktop or the agent's terminal; none of it is about this
# screen. GTK3_MODULES would show a program's dialogs in karchy's shell.
DROP = re.compile(r"^(WAYLAND_.*|DISPLAY|XAUTHORITY|HYPRLAND_.*|SWAYSOCK|I3SOCK|DBUS_.*|XDG_RUNTIME_DIR|XDG_SESSION_.*|"
                  r"XDG_VTNR|XDG_SEAT|XDG_CURRENT_DESKTOP|XDG_ACTIVATION_TOKEN|DESKTOP_STARTUP_ID|NO_AT_BRIDGE|AT_SPI_.*|GTK_A11Y|"
                  r"GTK3_MODULES|GTK_MODULES|GTK_USE_PORTAL|GDK_SCALE|GDK_DPI_SCALE|GDK_BACKEND|QT_SCALE_.*|QT_AUTO_SCREEN_.*|"
                  r"QT_SCREEN_SCALE_.*|QT_FONT_DPI|QT_QPA_PLATFORM|QT_ACCESSIBILITY|ELM_SCALE|GSK_RENDERER|LIBGL_.*|WLR_.*|"
                  r"TMPDIR|TMP|TEMP|DCONF_PROFILE|GNOME_KEYRING_.*|SSH_AUTH_SOCK|GPG_AGENT_INFO|INVOCATION_ID|JOURNAL_STREAM|NOTIFY_SOCKET|"
                  r"SYSTEMD_EXEC_PID|MANAGERPID.*|LISTEN_.*|PULSE_SERVER|PIPEWIRE_.*|KITTY_.*|TERM_PROGRAM.*|COLORTERM|VSCODE_.*|"
                  r"ELECTRON_.*|OZONE_PLATFORM|MOZ_.*|MESA_.*|DRI_PRIME|__.*)$")

OURS = re.compile(r"/karchy-agent-screen/screen-[a-z0-9]{6}/bin/?$")

# What a program asks on its first run, answered in the new profile before it
# starts, so the window opens to the program and not to a question. Found by
# comparing a profile before and after the question was answered.
SEEDS = {
    "brave-origin": {"Local State": {"brave": {"origin": {"free_tier_accepted": True}}}},  # its "purchase Origin" page
}


def environment(base, own):
    """base without what is about another screen, and with what is about this
    one. Its folder of browser commands (commands(), below) comes first."""
    env = {k: v for k, v in base.items() if not DROP.match(k)}
    env.update(own)
    paths = [p for p in (env.get("PATH") or "/usr/local/bin:/usr/bin").split(":") if p and not OURS.search(p)]
    env["PATH"] = ":".join([env["KARCHY_AGENT_BIN"], *paths] if env.get("KARCHY_AGENT_BIN") else paths)
    return env


def find(program, env):
    """The program itself, never the stand-in commands() made for it."""
    paths = [p for p in (env.get("PATH") or "").split(":") if not OURS.search(p)]
    return shutil.which(program, path=":".join(paths))


def program_of(argv):
    """The index of the program in a command line that may start with env."""
    index = 0
    if argv and os.path.basename(argv[0]) == "env":
        index = 1
        while index < len(argv) - 1 and (argv[index].startswith("-") or "=" in argv[index]):
            index += 2 if argv[index] in ("-u", "--unset", "-C", "--chdir") else 1
    return index


def family(folder):
    """What a program's folder holds: chromium (a Chromium browser or an
    Electron app), editor (VS Code or one made from it), firefox (a Gecko
    program), office (LibreOffice) or None. By the files these leave beside
    the program, so a new browser or fork needs no list of names."""
    def has(*names):
        return all((folder / name).exists() for name in names)
    if has("omni.ja", "application.ini"):
        return "firefox"
    if has("program/bootstraprc") or has("bootstraprc"):
        return "office"
    if has("resources.pak") or has("chrome_100_percent.pak") or has("resources/app.asar"):
        return "editor" if has("resources/app/product.json") else "chromium"
    return None


def reaches(path, depth=0):
    """A program and what it starts, if it is a launcher script: the paths
    it names and the commands it hands itself to, three deep. Real paths,
    the program first."""
    if not path:
        return []
    real = os.path.realpath(path)
    found = [real]
    if depth > 2 or not os.path.isfile(real):
        return found
    try:
        with open(real, "rb") as handle:
            head = handle.read(8192)
    except OSError:
        return found
    if not head.startswith(b"#!"):
        return found
    named = [os.fsdecode(p) for p in re.findall(rb"(?<![\w$}])/[^\s\"'$;|&()<>]+", head[2:])]
    named += [shutil.which(os.fsdecode(w)) for w in re.findall(rb"\bexec\s+(?:-\S+\s+)*([A-Za-z0-9_.+-]+)", head)]
    for other in dict.fromkeys(n for n in named if n and os.path.exists(n)):
        found += [r for r in reaches(other, depth + 1) if r not in found]
    return found


def kind_of(path):
    """The family of a program, or of what its launcher script starts."""
    for real in reaches(path):
        kind = family(Path(real) if os.path.isdir(real) else Path(real).parent)
        if kind:
            return kind
    return None


def prepare(argv, env, profiles):
    """argv with a profile of its own where the program needs one, and the
    kind it was. A profile the caller chose is left alone."""
    index = program_of(argv)
    path = argv[index] if "/" in argv[index] else find(argv[index], env) or argv[index]
    kind = kind_of(path)
    if not kind:
        return argv, None
    name = re.sub(r"[^A-Za-z0-9._-]", "-", os.path.basename(path)) or "app"
    folder = Path(profiles) / name
    head, rest = [*argv[:index], path], argv[index + 1:]
    if kind in ("chromium", "editor"):
        extra = ["--force-renderer-accessibility"]
        if not any(a.startswith("--user-data-dir") for a in rest):
            folder.mkdir(parents=True, exist_ok=True)
            seed(folder, os.path.basename(path))
            extra += [f"--user-data-dir={folder}", "--password-store=basic"]
            if kind == "chromium":
                extra += ["--no-first-run", "--no-default-browser-check"]
            else:
                # A new profile is a first run: without this a sign-in dialog
                # covers the window. And the person's extensions stay theirs.
                extra.append("--skip-welcome")
                if not any(a.startswith("--extensions-dir") for a in rest):
                    extra.append(f"--extensions-dir={folder / 'extensions'}")
        if not any(a.startswith("--ozone-platform") for a in rest):
            extra.append("--ozone-platform=wayland")
        return [*head, *extra, *rest], kind
    if kind == "firefox":
        if not {"-P", "--profile", "-profile", "--ProfileManager"} & set(rest):
            folder.mkdir(parents=True, exist_ok=True)
            prefs = {"browser.shell.checkDefaultBrowser": "false", "browser.aboutwelcome.enabled": "false",
                     "datareporting.policy.dataSubmissionEnabled": "false", "browser.startup.homepage_override.mstone": '"ignore"',
                     "accessibility.force_disabled": "-1", "termsofuse.bypassNotification": "true"}
            (folder / "user.js").write_text("".join(f'user_pref("{k}", {v});\n' for k, v in prefs.items()))
            return [*head, "--no-remote", "--profile", str(folder), *rest], kind
        return [*head, *rest], kind
    if not any(a.startswith("-env:UserInstallation") for a in rest):
        return [*head, f"-env:UserInstallation=file://{folder}", *rest], kind
    return [*head, *rest], kind


def seed(folder, program):
    """Write a program's first-run answers into its new profile."""
    for name, values in SEEDS.get(program, {}).items():
        file = Path(folder) / name
        if not file.exists():
            file.parent.mkdir(parents=True, exist_ok=True)
            file.write_text(json.dumps(values))


FIELDS = re.compile(r"%[fFuUdDnNickvm]")


def entry_command(exec_line, files, name=""):
    """A desktop entry's Exec as argv, with files or addresses put in."""
    argv = []
    for word in shlex.split(exec_line):
        if word in ("%f", "%u"):
            argv += files[:1]
        elif word in ("%F", "%U"):
            argv += files
        elif word == "%c":
            argv.append(name)
        elif word in ("%i", "%k"):
            continue
        else:
            argv.append(FIELDS.sub("", word.replace("%%", "\0")).replace("\0", "%"))
    if files and not re.search(r"(?<!%)%[fFuU]", exec_line):
        argv += files
    return argv


def overrides(folder, commands, runner, path):
    """For each installed app of the families above: a desktop entry that
    starts it through `runner`, so a link clicked in an app opens on this
    screen and not in the open browser, and a command of its name, so one
    started by name (`code .` in a terminal, a test that opens the browser)
    gets this screen's profile too."""
    folder, commands = Path(folder), Path(commands)
    folder.mkdir(parents=True, exist_ok=True)
    commands.mkdir(parents=True, exist_ok=True)
    for base in ("/usr/local/share/applications", "/usr/share/applications"):
        for entry in sorted(Path(base).glob("*.desktop")):
            target = folder / entry.name
            if target.exists():
                continue
            try:
                text = entry.read_text(errors="replace")
                first = re.search(r"^Exec=(.*)$", text, re.M)
                argv = shlex.split(first[1]) if first else []
            except (OSError, ValueError):
                continue
            name = argv and argv[program_of(argv)]
            program = name and (name if "/" in name else shutil.which(name, path=path))
            if not program or not kind_of(program):
                continue
            target.write_text(re.sub(r"^Exec=", f"Exec={runner} ", text, flags=re.M)
                              .replace("\nDBusActivatable=true", "\nDBusActivatable=false"))
            command = commands / os.path.basename(name)
            if not command.exists():
                command.write_text(f'#!/bin/sh\nexec {runner} {shlex.quote(program)} "$@"\n')
                command.chmod(0o700)
