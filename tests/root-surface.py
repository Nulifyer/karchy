#!/usr/bin/env python3
"""Everything on a karchy computer that runs as root, or decides who may, is
on a list a reviewer reads (tests/root-surface.allow), and holds to karchy's
rules for root code (D-50, D-55, D-337).

Usage: tests/root-surface.py [repo]   (default: the checkout this file is in)

It installs every package the way packaging/build does (each PKGBUILD's
package() into a folder of its own, from a copy of the working tree with
git's file modes), then reads what was installed:

  polkit actions    each one listed with its defaults; never "yes" for a
                    remote or inactive session; exec.path a program a
                    package installs under /usr, not writable by anyone but
                    root, with one action per program and no
                    org.freedesktop.policykit.imply
  polkit rules      each file run (tests/polkit-rules.js) against every
                    action and every kind of subject: what it answers other
                    than "not handled" must be the grant listed for it, and
                    only for a local, active member of wheel
  sudoers, PAM,     listed, and pinned by a hash of their lines: a change
  tmpfiles, sysctl, is a change to the list
  package scripts
  pacman hooks,     listed; each runs a packaged program under /usr
  system units,
  udev rules
  root programs     every program root runs (the above's, the dispatcher,
                    sleep, boot and initramfs hooks, and what they run in
                    turn) listed with how root comes to run it, and checked:
                    bash, sh or python3 -I; strict mode (set -euo pipefail
                    unless listed otherwise); shellcheck clean; no eval; no
                    source of a file a user can write; the caller's
                    environment unread (a test override only on a line
                    that checks EUID or in an if ((EUID != 0)) block); where a caller starts it (pkexec,
                    sudo, PAM, a pacman hook) PATH set to the system's and
                    a umask before it writes; started by pkexec and writing,
                    the caller's resource limits lifted (CPU time, file size,
                    memory, open files); "--" before a file command's
                    argument from the command line
  machine migrations listed and shellcheck clean
  installed files   none setuid or setgid, none writable by group or others
  callers           no pkexec or sudo of a path in a checkout or a home

Exit status 1 with one line per problem.
"""

import hashlib
import json
import os
import re
import shutil
import stat
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET

REPO = os.path.realpath(sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(__file__), ".."))
ALLOW = os.path.join(REPO, "tests", "root-surface.allow")
problems = []


def problem(message):
    problems.append(message)


# ------------------------------------------------------------ the allowlist

KINDS = {"unstaged", "action", "rule", "rule-grant", "sudo", "pam", "tmpfiles", "sysctl", "scriptlet",
         "hook", "unit", "udev", "migration", "root", "not-root", "sourced", "caller"}
CONTEXTS = {"pkexec", "sudo", "pam", "pacman-hook", "systemd", "udev", "dispatcher", "sleep", "boot",
            "initcpio", "helper", "migration"}
# Where a caller's process starts it: PATH and umask are the caller's unless
# the program sets them.
CALLER_STARTED = {"pkexec", "sudo", "pam", "pacman-hook"}
FLAGS = {"no-errexit", "no-pipefail", "no-nounset", "posix-sh", "sources-etc", "inline-shell", "no-wheel"}


def read_allow():
    entries = {}
    with open(ALLOW, encoding="utf-8") as f:
        for number, raw in enumerate(f, 1):
            line = raw.rstrip("\n")
            if not line.strip() or line.lstrip().startswith("#"):
                continue
            head, sep, reason = line.partition(" -- ")
            fields = head.split()
            where = f"root-surface.allow:{number}"
            if not sep or not reason.strip():
                problem(f"{where}: every entry ends with ' -- ' and why it is there")
                continue
            kind = fields[0]
            if kind not in KINDS or len(fields) < 2:
                problem(f"{where}: unknown entry '{head}'")
                continue
            key = (kind, fields[1])
            if kind == "rule-grant":
                key = (kind, fields[1], " ".join(fields[2:]))
            if key in entries:
                problem(f"{where}: {kind} {fields[1]} is listed twice")
            entries[key] = {"fields": fields[2:], "reason": reason.strip(), "where": where, "used": False}
    return entries


allow = read_allow()


def listed(kind, name, *extra):
    key = (kind, name, *extra)
    entry = allow.get(key)
    if entry:
        entry["used"] = True
    return entry


def flags_of(entry):
    return {f for f in entry["fields"] if f in FLAGS or f.startswith("env:")}


def pin(text, comment):
    """A hash of a file's lines that aren't comments or blank."""
    kept = [ln.strip() for ln in text.splitlines() if ln.strip() and not ln.strip().startswith(comment)]
    return "sha:" + hashlib.sha256("\n".join(kept).encode()).hexdigest()[:16]


def check_pin(kind, name, text, comment="#"):
    entry = listed(kind, name)
    want = pin(text, comment)
    if not entry:
        problem(f"{kind} {name}: not in root-surface.allow (add: {kind} {name} {want} -- <why>)")
        return None
    got = [f for f in entry["fields"] if f.startswith("sha:")]
    if got != [want]:
        problem(f"{kind} {name}: its lines changed; review them, then set {want} in {entry['where']}")
    return entry


# ------------------------------------------------- the packages, installed

work = tempfile.mkdtemp(prefix="karchy-root-surface-")
tree = os.path.join(work, "karchy")


def copy_tree():
    """The working tree as packaging/build packs it: tracked and untracked
    (not ignored) files, 644 or 755 as git keeps them, links as links."""
    files = subprocess.run(["git", "-C", REPO, "ls-files", "-co", "--exclude-standard", "-z"],
                           capture_output=True, check=True).stdout.decode().split("\0")
    for rel in files:
        if not rel:
            continue
        src = os.path.join(REPO, rel)
        dst = os.path.join(tree, rel)
        if not os.path.lexists(src):
            continue
        os.makedirs(os.path.dirname(dst), mode=0o755, exist_ok=True)
        if os.path.islink(src):
            os.symlink(os.readlink(src), dst)
        elif os.path.isfile(src):
            shutil.copyfile(src, dst)
            os.chmod(dst, 0o755 if os.stat(src).st_mode & 0o100 else 0o644)
    for dirpath, dirnames, _ in os.walk(tree):
        for d in dirnames:
            p = os.path.join(dirpath, d)
            if not os.path.islink(p):
                os.chmod(p, 0o755)


copy_tree()
by_hash = {}
for dirpath, _, filenames in os.walk(tree):
    for name in filenames:
        p = os.path.join(dirpath, name)
        if os.path.isfile(p) and not os.path.islink(p):
            with open(p, "rb") as f:
                by_hash.setdefault(hashlib.sha256(f.read()).hexdigest(), os.path.relpath(p, tree))

# What a PKGBUILD's package() expects beside it that only its real build has.
STUBS = {
    "karchy-hyprland-titlebars": 'mkdir -p "omarchy-hyprland-titlebars-$_upstream" && cd "$_" && '
                                 'touch CMakeLists.txt stub.cpp stub.hpp LICENSE LICENSE.MIT',
}
installed = {}   # "/usr/..." -> {"pkg", "path" (on disk), "repo" (source in the checkout or None)}
packages = sorted(os.listdir(os.path.join(tree, "packaging", "pkgbuilds")))
for pkg in packages:
    pkgbuild_dir = os.path.join(tree, "packaging", "pkgbuilds", pkg)
    if listed("unstaged", pkg):
        continue
    src = os.path.join(work, "src", pkg)
    dest = os.path.join(work, "pkg", pkg)
    os.makedirs(src)
    os.makedirs(dest)
    os.symlink(tree, os.path.join(src, "karchy"))
    for name in os.listdir(pkgbuild_dir):
        if name != "PKGBUILD":
            os.symlink(os.path.join(pkgbuild_dir, name), os.path.join(src, name))
    script = f"""set -e
umask 022
cd "$srcdir"
source "$1/PKGBUILD"
{STUBS.get(pkg, ':')}
cd "$srcdir"
# A package of dependencies alone (karchy-desktop) has no package().
if declare -F package >/dev/null; then package; fi
"""
    run = subprocess.run(["bash", "-c", script, "_", pkgbuild_dir],
                         env={"PATH": os.environ["PATH"], "HOME": os.path.join(work, "home"), "srcdir": src,
                              "pkgdir": dest, "LC_ALL": "C"},
                         capture_output=True, text=True)
    if run.returncode != 0:
        problem(f"package {pkg}: its package() failed here ({run.stderr.strip().splitlines()[-1:] or ''}); "
                "stage it, or list it 'unstaged' with why its files can't make anyone root")
        continue
    for dirpath, dirnames, filenames in os.walk(dest):
        for name in dirnames + filenames:
            p = os.path.join(dirpath, name)
            rel = "/" + os.path.relpath(p, dest)
            st = os.lstat(p)
            if stat.S_ISDIR(st.st_mode) and not os.path.islink(p):
                if st.st_mode & 0o022:
                    problem(f"{pkg}: folder {rel} is writable by group or others")
                continue
            info = {"pkg": pkg, "path": p, "repo": None, "mode": st.st_mode, "link": os.path.islink(p)}
            if not info["link"]:
                with open(p, "rb") as f:
                    info["repo"] = by_hash.get(hashlib.sha256(f.read()).hexdigest())
                if st.st_mode & (stat.S_ISUID | stat.S_ISGID):
                    problem(f"{pkg}: {rel} is setuid or setgid")
                if st.st_mode & 0o022:
                    problem(f"{pkg}: {rel} is writable by group or others")
            installed[rel] = info

for (kind, name, *_), entry in allow.items():
    if kind == "unstaged" and not os.path.isdir(os.path.join(tree, "packaging", "pkgbuilds", name)):
        problem(f"{entry['where']}: there is no package {name}")


def text_of(rel):
    with open(installed[rel]["path"], encoding="utf-8", errors="replace") as f:
        return f.read()


def resolve(rel):
    """An installed path through its links, inside the installed packages."""
    seen = 0
    while rel in installed and installed[rel]["link"] and seen < 8:
        target = os.readlink(installed[rel]["path"])
        rel = os.path.normpath(os.path.join(os.path.dirname(rel), target))
        seen += 1
    return rel


def under(rel, *prefixes):
    return any(rel.startswith(p) for p in prefixes)


def where(rel):
    info = installed.get(rel)
    return f"{rel} ({info['repo'] or info['pkg']})" if info else rel


# The programs root runs, with how it comes to run them.
runs = {}   # installed path -> set of contexts


def root_runs(rel, context, by):
    real = resolve(rel)
    if real not in installed:
        if under(real, "/usr/lib/karchy", "/usr/share/karchy", "/usr/bin/karchy"):
            problem(f"{by}: runs {rel}, which no package installs")
        return
    runs.setdefault(real, set()).add(context)


# ------------------------------------------------------------ polkit actions

ACTIONS = "/usr/share/polkit-1/actions/"
actions = {}
for rel in sorted(r for r in installed if r.startswith(ACTIONS)):
    try:
        root = ET.fromstring(text_of(rel))
    except ET.ParseError as e:
        problem(f"{where(rel)}: not valid XML ({e})")
        continue
    for action in root.iter("action"):
        aid = action.get("id")
        defaults = action.find("defaults")
        triple = "/".join((defaults.findtext(k) or "").strip() for k in ("allow_any", "allow_inactive", "allow_active"))
        annotations = {a.get("key"): (a.text or "").strip() for a in action.iter("annotate")}
        actions[aid] = {"file": rel, "defaults": triple, "exec": annotations.get("org.freedesktop.policykit.exec.path")}
        if "org.freedesktop.policykit.imply" in annotations:
            problem(f"action {aid}: implies other actions (org.freedesktop.policykit.imply)")
        any_, inactive, _ = triple.split("/")
        if "yes" in (any_, inactive):
            problem(f"action {aid}: allow_any or allow_inactive is yes: a remote or inactive session needs no password")
        entry = listed("action", aid)
        if not entry:
            problem(f"action {aid}: not in root-surface.allow (add: action {aid} {triple} -- <why>)")
        elif entry["fields"][:1] != [triple]:
            problem(f"action {aid}: its defaults are {triple}, the list says {' '.join(entry['fields'][:1])} "
                    f"({entry['where']})")

exec_paths = {}
for aid, a in sorted(actions.items()):
    path = a["exec"]
    if not path:
        problem(f"action {aid}: no exec.path; every karchy action is a pkexec program's")
        continue
    exec_paths.setdefault(path, []).append(aid)
    if not under(path, "/usr/lib/", "/usr/share/karchy/bin/"):
        problem(f"action {aid}: exec.path {path} is not under /usr/lib or /usr/share/karchy/bin")
    info = installed.get(path)
    if not info:
        problem(f"action {aid}: exec.path {path} is a file no package installs")
        continue
    if info["link"] or not info["mode"] & 0o100:
        problem(f"action {aid}: exec.path {path} is not a program file (pkexec resolves links)")
    root_runs(path, "pkexec", f"action {aid}")
for path, ids in exec_paths.items():
    if len(ids) > 1:
        problem(f"exec.path {path} has {len(ids)} actions ({', '.join(ids)}); pkexec takes one")

# ------------------------------------------------------------- polkit rules

RULES = "/usr/share/polkit-1/rules.d/"
rule_files = sorted(r for r in installed if r.startswith(RULES) or r.startswith("/etc/polkit-1/rules.d/"))
for rel in rule_files:
    text = text_of(rel)
    name = rel.rsplit("/", 1)[1]
    entry = listed("rule", name)
    code = re.sub(r"//[^\n]*", "", text)
    ids = set(re.findall(r'action\.id\s*[!=]==?\s*"([^"]+)"', code))
    if not entry:
        problem(f"rule {name}: not in root-surface.allow (add: rule {name} <action id> local+active+wheel -- <why>)")
        continue
    want_id = entry["fields"][0] if entry["fields"] else ""
    if ids != {want_id}:
        problem(f"rule {name}: names the actions {sorted(ids)}; the list says it is for {want_id} alone")
    for needed in ("subject.local", "subject.active"):
        if needed not in code:
            problem(f"rule {name}: doesn't check {needed}")
    if "no-wheel" not in flags_of(entry) and 'subject.isInGroup("wheel")' not in code:
        problem(f"rule {name}: doesn't check that the subject is in wheel")

details = {}   # action id -> [details] to try, from the listed grants and their near misses
for (kind, *key), entry in allow.items():
    if kind != "rule-grant":
        continue
    rule_name, detail_text = key
    rule = allow.get(("rule", rule_name))
    if not rule:
        problem(f"{entry['where']}: rule-grant for a rule that isn't listed")
        continue
    aid = rule["fields"][0]
    pairs = dict(p.split("=", 1) for p in detail_text.split("&") if "=" in p)
    pairs = {k: v.replace("\\s", " ") for k, v in pairs.items()}
    details.setdefault(aid, []).append(pairs)


def near_misses(good):
    """The ways a value a rule allows could be stretched."""
    out = []
    for key, value in good.items():
        for bad in (value + " ", value + "\n", " " + value, value + " x", value + ";id", value + " && id",
                    value.upper(), value.replace(" ", "  "), value + "\nreconnect", value[:-1], value + "/",
                    value.replace("/usr/lib/", "/usr/lib/../lib/"), value.replace("/usr/lib/", "/tmp/"),
                    value.replace("/usr/lib/", "/home/ada/"), "", value.split(" ")[0]):
            out.append({**good, key: bad})
        out.append({k: v for k, v in good.items() if k != key})
    return out


cases = {"actions": sorted(set(actions) | {
    "org.freedesktop.systemd1.manage-units", "org.freedesktop.systemd1.manage-unit-files",
    "org.freedesktop.login1.power-off", "org.freedesktop.policykit.exec", "org.freedesktop.udisks2.filesystem-mount",
    "org.freedesktop.NetworkManager.settings.modify.system", "org.example.unknown"}), "details": {}}
for aid in cases["actions"]:
    tries = []
    for good in details.get(aid, []):
        tries.append(good)
        tries.extend(near_misses(good))
    if aid == "org.freedesktop.systemd1.manage-units":
        for unit in ("karchy-bees.service", "sshd.service", "karchy-wifi-regdomain.service.d", "karchy-vpn-guard.service"):
            for verb in ("start", "stop", "restart", "enable"):
                tries.append({"unit": unit, "verb": verb})
    if aid == "org.karchy.vpn.control":
        for argv in ("boot", "shutdown", "prepare eth0", "start", "refresh", "status", "mode", "mode off on"):
            tries.append({"command_line": f"/usr/lib/karchy-vpn/control {argv}", "program": "/usr/lib/karchy-vpn/control"})
    cases["details"][aid] = tries
cases_file = os.path.join(work, "cases.json")
with open(cases_file, "w") as f:
    json.dump(cases, f)
engine = shutil.which("node") or shutil.which("bun")
grants = []
if not engine:
    problem("neither node nor bun is here to run the polkit rules")
elif rule_files:
    ran = subprocess.run([engine, os.path.join(REPO, "tests", "polkit-rules.js"), cases_file,
                          *[installed[r]["path"] for r in rule_files]], capture_output=True, text=True)
    if ran.returncode != 0:
        problem(f"the polkit rules didn't run: {ran.stderr.strip()[-400:]}")
    else:
        grants = json.loads(ran.stdout)

LOOSER = {"yes", "auth_self", "auth_self_keep"}
granted = set()
for g in grants:
    name, aid, s = g["file"], g["action"], g["subject"]
    rule = allow.get(("rule", name))
    if not rule:
        continue
    if g["result"] not in LOOSER:
        continue
    who = f"local={s['local']} active={s['active']} wheel={s['wheel']}"
    if not (s["local"] and s["active"] and (s["wheel"] or "no-wheel" in flags_of(rule))):
        problem(f"rule {name}: answers {g['result']} for {aid} to a subject that is not a local, active member "
                f"of wheel ({who})")
        continue
    if aid != rule["fields"][0]:
        problem(f"rule {name}: answers {g['result']} for {aid}, which it isn't listed for")
        continue
    listed_details = details.get(aid, [])
    if listed_details and g["details"] not in listed_details:
        problem(f"rule {name}: answers {g['result']} for {aid} with {json.dumps(g['details'])}, "
                "which no rule-grant line allows")
        continue
    if not listed_details and g["details"]:
        # A rule for a whole action answers the same whatever the details.
        pass
    granted.add((name, json.dumps(g["details"], sort_keys=True)))
for (kind, *key), entry in allow.items():
    if kind == "rule-grant":
        rule_name, detail_text = key
        pairs = {k: v.replace("\\s", " ") for k, v in (p.split("=", 1) for p in detail_text.split("&") if "=" in p)}
        entry["used"] = True
        if (rule_name, json.dumps(pairs, sort_keys=True)) not in granted:
            problem(f"{entry['where']}: rule {rule_name} doesn't grant {detail_text}; take the line out")
for rel in rule_files:
    name = rel.rsplit("/", 1)[1]
    if allow.get(("rule", name)) and not any(n == name for n, _ in granted):
        problem(f"rule {name}: grants nothing to a local, active member of wheel; is it still needed?")

# --------------------------------------------- sudoers, PAM and other pins

for rel in sorted(r for r in installed if r.startswith("/etc/sudoers.d/")):
    text = text_of(rel)
    entry = check_pin("sudo", rel.rsplit("/", 1)[1], text)
    for line in text.splitlines():
        line = line.split("#", 1)[0].strip()
        found = re.search(r"NOPASSWD:\s*(\S+)(.*)$", line)
        if not found:
            continue
        command, args = found.group(1), found.group(2).strip()
        if command == "ALL" or not command.startswith("/usr/"):
            problem(f"sudo {rel}: NOPASSWD for {command}")
            continue
        if re.search(r"[*?]|\bALL\b", args) or not args:
            problem(f"sudo {rel}: NOPASSWD {command} takes any arguments ({args or 'none named'})")
        root_runs(command, "sudo", f"sudo {rel}")

for rel in sorted(r for r in installed if r.startswith("/etc/pam.d/") or r.startswith("/usr/lib/pam.d/")):
    text = text_of(rel)
    check_pin("pam", rel.rsplit("/", 1)[1], text)
    for line in text.splitlines():
        line = line.split("#", 1)[0]
        if "pam_exec.so" in line:
            program = next((w for w in line.split() if w.startswith("/")), None)
            if program:
                root_runs(program, "pam", f"pam {rel}")
            else:
                problem(f"pam {rel}: pam_exec without an absolute program")
        if re.search(r"^\s*-?auth\s+sufficient\s+pam_(permit|rootok)\.so", line):
            problem(f"pam {rel}: {line.strip()}")

for rel in sorted(r for r in installed if re.match(r"/usr/lib/tmpfiles\.d/|/etc/tmpfiles\.d/|/usr/lib/sysusers\.d/", r)):
    text = text_of(rel)
    check_pin("tmpfiles", rel.rsplit("/", 1)[1], text)
    for line in text.splitlines():
        fields = line.split()
        if not fields or fields[0].startswith("#") or len(fields) < 2:
            continue
        if re.match(r"/(home|tmp|var/tmp|run/user)(/|$)", fields[1]):
            problem(f"tmpfiles {rel}: {line.strip()} is in a folder users write")

SECURITY_SYSCTLS = re.compile(r"^-?\s*(fs\.protected_|fs\.suid_dumpable|kernel\.(yama\.ptrace_scope|kptr_restrict|"
                              r"dmesg_restrict|unprivileged_bpf_disabled|unprivileged_userns_clone|kexec_load_disabled|"
                              r"perf_event_paranoid|sysrq|modules_disabled)|user\.max_user_namespaces)")
for rel in sorted(r for r in installed if re.match(r"/(usr/lib|etc)/sysctl\.d/", r)):
    text = text_of(rel)
    check_pin("sysctl", rel.rsplit("/", 1)[1], text)
    for line in text.splitlines():
        if SECURITY_SYSCTLS.match(line.strip()):
            problem(f"sysctl {rel}: {line.strip()} changes a kernel protection")

for pkg in packages:
    pkgbuild = os.path.join(tree, "packaging", "pkgbuilds", pkg, "PKGBUILD")
    with open(pkgbuild, encoding="utf-8") as f:
        found = re.search(r"^install=['\"]?([^'\"\s]+)", f.read(), re.M)
    if found:
        script = os.path.join(tree, "packaging", "pkgbuilds", pkg, found.group(1))
        with open(script, encoding="utf-8") as f:
            check_pin("scriptlet", f"{pkg}/{found.group(1)}", f.read())

# ------------------------------------------- hooks, units, udev, and so on

for rel in sorted(r for r in installed if r.startswith("/usr/share/libalpm/hooks/") or r.startswith("/etc/pacman.d/hooks/")):
    text = text_of(rel)
    name = rel.rsplit("/", 1)[1]
    entry = listed("hook", name)
    execs = re.findall(r"^\s*Exec\s*=\s*(.+)$", text, re.M)
    if not entry:
        problem(f"hook {name}: not in root-surface.allow (add: hook {name} -- <why>)")
    for command in execs:
        program = command.split()[0]
        if not program.startswith("/"):
            problem(f"hook {name}: Exec {program} is not an absolute path")
        elif program in ("/bin/sh", "/usr/bin/sh", "/bin/bash", "/usr/bin/bash"):
            if not entry or "inline-shell" not in flags_of(entry):
                problem(f"hook {name}: Exec is inline shell; list it with inline-shell after reviewing it")
            elif re.search(r"\$|`|/home|/tmp", command.split(None, 1)[1]):
                problem(f"hook {name}: its inline shell expands something or names a user's folder")
        else:
            if not under(program, "/usr/"):
                problem(f"hook {name}: Exec {program} is not under /usr")
            root_runs(program, "pacman-hook", f"hook {name}")

UNIT_DIRS = ("/usr/lib/systemd/system/", "/etc/systemd/system/")
EXEC = re.compile(r"^[ \t]*(Exec(?:Start|StartPre|StartPost|Stop|StopPost|Reload|Condition))[ \t]*=[ \t]*(.*)$", re.M)
for rel in sorted(r for r in installed if under(r, *UNIT_DIRS)):
    info = installed[rel]
    name = rel.split("/systemd/system/", 1)[1]
    if info["link"]:
        target = os.readlink(info["path"])
        if "/" in name and not re.fullmatch(r"\.\./[\w@.-]+", target):
            problem(f"unit {name}: links to {target}, outside the unit folder")
        continue
    text = text_of(rel)
    entry = listed("unit", name)
    if not entry:
        problem(f"unit {name}: not in root-surface.allow (add: unit {name} -- <why>)")
    user = re.search(r"^\s*(User|DynamicUser)\s*=\s*(\S+)", text, re.M)
    for key, command in EXEC.findall(text):
        command = command.strip()
        if not command:
            continue
        program = command.lstrip("-@:+!|").split()[0]
        if not program.startswith("/usr/"):
            problem(f"unit {name}: {key} runs {program}, not a program under /usr")
        if re.search(r"(/home|/tmp/|/var/tmp|%h|\$HOME|/run/user)", command):
            problem(f"unit {name}: {key} names a user's folder: {command}")
        if not user:
            root_runs(program, "systemd", f"unit {name}")
    for key, path in re.findall(r"^\s*(Path\w+|ConditionPath\w+)\s*=\s*!?(\S+)", text, re.M):
        if re.match(r"/(home|tmp|var/tmp|run/user)(/|$)", path) and key.startswith("Path"):
            problem(f"unit {name}: {key} watches {path}, which users write")

for rel in sorted(r for r in installed if r.startswith("/usr/lib/udev/rules.d/") or r.startswith("/etc/udev/rules.d/")):
    text = text_of(rel)
    name = rel.rsplit("/", 1)[1]
    if not listed("udev", name):
        problem(f"udev {name}: not in root-surface.allow (add: udev {name} -- <why>)")
    for key, command in re.findall(r'(RUN|PROGRAM|IMPORT\{program\})\s*\+?=\s*"([^"]*)"', text):
        program = command.split()[0] if command else ""
        if program.startswith("builtin") or key == "RUN" and command.startswith("builtin"):
            continue
        if not program.startswith("/usr/"):
            problem(f"udev {name}: {key} runs {program}, not a program under /usr")
        root_runs(program, "udev", f"udev {name}")
    for unit in re.findall(r'SYSTEMD_WANTS\}\+?="([^"]+)"', text):
        if f"/usr/lib/systemd/system/{unit}" not in installed and not unit.endswith("@.service"):
            problem(f"udev {name}: wants {unit}, which no package installs")

for prefix, context in (("/usr/lib/NetworkManager/dispatcher.d/", "dispatcher"), ("/etc/NetworkManager/dispatcher.d/", "dispatcher"),
                        ("/usr/lib/systemd/system-sleep/", "sleep"), ("/etc/boot/hooks/", "boot"),
                        ("/usr/lib/initcpio/", "initcpio")):
    for rel in sorted(r for r in installed if r.startswith(prefix)):
        if installed[rel]["link"] and resolve(rel) not in installed:
            problem(f"{rel}: a link to nothing a package installs")
            continue
        root_runs(rel, context, rel)

for rel in sorted(r for r in installed if re.match(r"/usr/share/dbus-1/(system\.d|system-services)/|/etc/dbus-1/system\.d/", r)):
    problem(f"{where(rel)}: a D-Bus system service or policy; root-surface.py has no checks for these yet")

# ---------------------------------------------- what root's programs run

ROOT_DIRS = ("/usr/lib/karchy/", "/usr/lib/karchy-vpn/", "/usr/lib/karchy-vm/", "/usr/lib/karchy-hyprland-titlebars/")
programs_in_root_dirs = {r for r in installed if under(r, *ROOT_DIRS) and not installed[r]["link"]
                         and (installed[r]["mode"] & 0o100 or r.endswith(".sh"))}


def assignments(text):
    out = {}
    for name, value in re.findall(r"^\s*(?:readonly\s+|local\s+|export\s+)?([A-Za-z_]\w*)=([^\s;]+)", text, re.M):
        value = value.strip("\"'")
        for other, known in out.items():
            value = value.replace("${%s}" % other, known).replace("$" + other, known)
        out.setdefault(name, value)
    return out


def code_lines(text):
    """Lines that aren't comments, here-doc bodies of other languages
    excepted (good enough for these scripts)."""
    for line in text.splitlines():
        stripped = line.strip()
        if stripped.startswith("#") or not stripped:
            continue
        yield line


def sourced_files(rel, text):
    out = []
    names = assignments(text)
    for line in code_lines(text):
        for target in re.findall(r"(?:^|[;&|]\s*|\bthen\s+|\bdo\s+)(?:source|\.)\s+([\"']?[/$~][^\s;|&)]*)", line):
            target = target.strip("\"'")
            for name, value in names.items():
                target = target.replace("${%s}" % name, value).replace("$" + name, value)
            out.append(target)
    return out


# What a machine migration runs, root runs (karchy update, as root).
machine = os.path.join(tree, "migrations", "machine")
for name in sorted(os.listdir(machine)) if os.path.isdir(machine) else []:
    if name.endswith(".sh"):
        with open(os.path.join(machine, name), encoding="utf-8") as f:
            for path in re.findall(r"(/usr/(?:lib|share|bin)/[\w@.+/-]+)", "\n".join(code_lines(f.read()))):
                real = resolve(path)
                if real in installed and not installed[real]["link"] and installed[real]["mode"] & 0o100:
                    runs.setdefault(real, set()).add("migration")
queue = sorted(runs)
seen = set()
callers = {}
while queue:
    rel = queue.pop()
    if rel in seen:
        continue
    seen.add(rel)
    # Run as someone else (setpriv, runuser, the session): what it runs isn't root's.
    if ("not-root", rel) in allow:
        continue
    text = text_of(rel)
    if text.startswith("#!/usr/bin/python3"):
        # What python runs is in its subprocess lists, not its docstrings.
        text = re.sub(r'"""[\s\S]*?"""', "", text)
    names = assignments(text)
    for path in sourced_files(rel, text):
        if path in installed:
            names.update(assignments(text_of(path)))
    body = "\n".join(code_lines(text))
    for name, value in names.items():
        body = body.replace("${%s}" % name, value).replace("$" + name, value)
    called = set(re.findall(r"(/usr/(?:lib|share|bin)/[\w@.+/-]+)", body))
    # A karchy command by name where a command goes.
    called |= {"/usr/bin/" + w for w in re.findall(
        r"(?:^|[;&|(]|\$\(|\bthen|\bdo|\belse|\bexec|\bif|\bwhile|\buntil|!)\s*"
        r"(?:env\s+(?:-i\s+)?(?:\w+=\S*\s+)*)?(karchy-[a-z0-9-]+)(?![\w.@/)|-])", body, re.M)
        if "/usr/bin/" + w in installed}
    for path in called:
        real = resolve(path)
        if real in installed and real != rel and not installed[real]["link"] and (
                installed[real]["mode"] & 0o100) and not real.endswith(".service"):
            runs.setdefault(real, set()).add("helper")
            callers.setdefault(real, set()).add(rel)
            queue.append(real)

for rel in sorted(programs_in_root_dirs - set(runs)):
    if not (listed("not-root", rel) or listed("sourced", rel) or listed("root", rel)):
        problem(f"{where(rel)}: in a folder of root's programs but not in root-surface.allow "
                "(root <path> <how root runs it> -- <why>, or not-root/sourced)")

SHELLCHECK = shutil.which("shellcheck")
# Every check at style level but two: `a && b || fail` is how these programs
# stop at the first failure (SC2015), and awk and jq programs are
# single-quoted on purpose (SC2016).
SHELLCHECK_SKIP = "SC2015,SC2016"
if not SHELLCHECK:
    problem("shellcheck is needed (pacman -S shellcheck; apt-get install shellcheck)")
USER_ENV = re.compile(r"\$\{?(HOME|USER|LOGNAME|XDG_[A-Z_]+|DISPLAY|WAYLAND_DISPLAY|DBUS_SESSION_BUS_ADDRESS|"
                      r"SUDO_USER|SUDO_COMMAND|SHELL|TERM|LANG|LC_[A-Z]+|KARCHY_[A-Z_]+|HYPRCTL|PACMAN|EDITOR|"
                      r"TMPDIR|PWD|OLDPWD|PYTHON\w*|LD_\w+|BASH_ENV|ENV|IFS|CDPATH|GLOBIGNORE)\b")
EVAL = r"(?:^|[;&|({]|\bthen|\bdo|\belse|\bexec)\s*eval\s"
SYSTEM_PATH = {"/usr/bin", "/usr/sbin", "/bin", "/sbin", "/usr/local/bin", "/usr/local/sbin"}
FILE_COMMANDS = (r"(?:^|[;&|({]|\bthen|\bdo|\belse|\bsudo|\bexec)\s*(?:command\s+)?"
                 r"(rm|mv|cp|chmod|chown|chgrp|ln|mkdir|rmdir|touch|install|truncate|tee|stat|realpath|readlink|cat|head|tail)\s")


def top_level(lines):
    """The lines outside function bodies (a body ends at a } in column 0)."""
    inside = False
    for line in lines:
        if re.match(r"^[\w-]+\s*\(\)\s*\{?\s*(#.*)?$", line) or re.match(r"^function\s", line):
            inside = not line.rstrip().endswith("}")
            continue
        if inside:
            inside = not line.startswith("}")
            continue
        yield line


def not_root_lines(lines):
    """The lines only a process that isn't root runs: an if ((EUID != 0))
    block, or the else of an if ((EUID == 0)) one (the shell's own test of
    who it is, which no environment changes)."""
    out, stack = set(), []  # per open if: True/False while in a non-root branch, None otherwise
    for n, line in enumerate(lines):
        code = line.split("#", 1)[0]
        opening = re.match(r"\s*if\s+\(\(\s*EUID\s*(!=|==)\s*0\s*\)\)\s*;\s*then\s*$", code)
        if opening:
            stack.append(opening.group(1) == "!=")
            continue
        if re.match(r"\s*if\b", code) and not re.search(r"\bfi\s*$", code):
            stack.append(None)
        elif re.match(r"\s*fi\b", code) and stack:
            stack.pop()
            continue
        elif re.match(r"\s*else\b", code) and stack and stack[-1] is not None:
            stack[-1] = not stack[-1]
            continue
        elif re.match(r"\s*elif\b", code) and stack and stack[-1] is not None:
            stack[-1] = None
        if any(stack):
            out.add(n)
    return out


def check_script(rel, contexts, entry):
    flags = flags_of(entry) if entry else set()
    label = where(rel)
    text = text_of(rel)
    first = text.splitlines()[0] if text else ""
    sourced = [p for p in sourced_files(rel, text)]
    included = text + "".join("\n" + text_of(p) for p in sourced if p in installed)
    if first.startswith("#!/usr/bin/python3") or first.startswith("#!/usr/bin/env python"):
        if first.strip() != "#!/usr/bin/python3 -I":
            problem(f"{label}: python as root runs isolated: #!/usr/bin/python3 -I")
        for bad in (r"os\.system\(", r"shell\s*=\s*True", r"\beval\(", r"\bexec\(", r"os\.popen\("):
            if re.search(bad, text):
                problem(f"{label}: {bad.replace(chr(92), '')} in a program root runs")
        if "pkexec" in contexts and not re.search(r"resource\.setrlimit\(\s*limit,\s*\(resource\.RLIM_INFINITY", text):
            problem(f"{label}: started by pkexec but keeps the caller's resource limits (lift_limits(), as disk-manage has)")
        for var in re.findall(r"environ(?:\.get\(\s*[\"'](\w+)|\[\s*[\"'](\w+)[\"']\](?!\s*=[^=]))", text):
            var = "".join(var)
            if f"env:{var}" not in flags:
                problem(f"{label}: reads ${var} from the caller's environment (list env:{var} once the "
                        "program ignores it as root)")
        return
    shell = "bash"
    if first.strip() in ("#!/bin/sh", "#!/usr/bin/sh"):
        shell = "sh"
        if "posix-sh" not in flags:
            problem(f"{label}: #!/bin/sh; karchy's root programs are bash (or list posix-sh with why)")
    elif first.strip() not in ("#!/bin/bash", "#!/usr/bin/bash") and "initcpio" not in contexts:
        problem(f"{label}: starts '{first}', not #!/bin/bash")
    sets = " ".join(re.findall(r"^\s*set\s+(-[^#\n]*)", included, re.M))
    letters = "".join(re.findall(r"(?:^|\s)-([a-zA-Z]+)", sets))
    if "initcpio" not in contexts:
        if "u" not in letters and "nounset" not in sets and "no-nounset" not in flags:
            problem(f"{label}: no set -u")
        if shell == "bash" and "pipefail" not in sets and "no-pipefail" not in flags:
            problem(f"{label}: no set -o pipefail")
        if "e" not in letters and "errexit" not in sets and "no-errexit" not in flags:
            problem(f"{label}: no set -e (or list no-errexit with why each failure is handled)")
    lines = list(code_lines(text))
    for line in lines:
        if re.search(EVAL, line):
            problem(f"{label}: eval: {line.strip()}")
    for target in sourced:
        if not (target.startswith("/usr/lib/") or target.startswith("/usr/share/karchy/")
                or (target.startswith("/etc/") and "sources-etc" in flags)):
            problem(f"{label}: sources {target}, which a user may be able to write")
    env_allowed = [f.split(":", 1)[1] for f in flags if f.startswith("env:")]
    names = assignments(included)
    unprivileged = not_root_lines(lines)
    for n, line in enumerate(lines):
        if n in unprivileged:
            continue
        for var in USER_ENV.findall(line):
            if var in names or var in ("IFS",) or any(
                    var == e or e.endswith("*") and var.startswith(e[:-1]) for e in env_allowed):
                continue
            if re.search(r"\bEUID\b", line):
                continue
            problem(f"{label}: reads ${var}, which comes from whoever started it: {line.strip()}")
    if contexts & CALLER_STARTED:
        paths = re.findall(r"^\s*(?:export\s+)?PATH=([^\s;]+)", included, re.M)
        if not paths:
            problem(f"{label}: started by a caller ({', '.join(sorted(contexts & CALLER_STARTED))}) but doesn't set PATH")
        for value in paths:
            if not set(value.strip("\"'").split(":")) <= SYSTEM_PATH:
                problem(f"{label}: PATH={value} holds a folder that isn't the system's")
        writes = re.search(FILE_COMMANDS.replace("rm|mv", "mv").replace("|stat|realpath|readlink|cat|head|tail", "")
                           + r"|>>?\s*[\"$/][^&]|\bmktemp\b|\bsed\s+-i", "\n".join(
                               ln for ln in lines if "/dev/null" not in ln or re.search(r"\bmktemp\b|\binstall\s", ln)),
                           re.M)
        if writes and not re.search(r"^\s*umask\s+0?[0-7]{3}", included, re.M):
            problem(f"{label}: started by a caller, writes files, but keeps the caller's umask")
        lifted = {letter for found in re.findall(r'^\s*for limit in ([a-z ]+); do ulimit -"\$limit" unlimited', included, re.M)
                  for letter in found.split()}
        if "pkexec" in contexts and writes and not {"t", "f", "d", "v"} <= lifted:
            problem(f"{label}: started by pkexec, writes, but keeps the caller's resource limits; lift them after the umask "
                    "as the other helpers do (for limit in t f d v; do ulimit -\"$limit\" unlimited ...)")
        for line in top_level(lines):
            if re.search(FILE_COMMANDS + r'[^|;&]*\s"?\$(\{?[1-9@*]|\{@)', line) and " -- " not in line:
                problem(f"{label}: a command line argument reaches a file command without --: {line.strip()}")
    if SHELLCHECK and installed[rel]["repo"]:
        source = os.path.join(tree, installed[rel]["repo"])
        args = [SHELLCHECK, "-x", "-S", "style", "-e", SHELLCHECK_SKIP, "-f", "gcc", "-s", shell, "-P", "SCRIPTDIR", source]
        if "initcpio" in contexts:
            args[1:1] = ["-e", "SC2034,SC2154"]
        out = subprocess.run(args, capture_output=True, text=True, cwd=os.path.dirname(source)).stdout
        for line in out.splitlines():
            problem(f"shellcheck {line.replace(tree + '/', '')}")


for rel, contexts in sorted(runs.items()):
    if listed("not-root", rel):
        continue
    entry = listed("root", rel)
    if not entry:
        by = f"; run by {', '.join(sorted(callers.get(rel, [])))}" if callers.get(rel) else ""
        problem(f"{where(rel)}: root runs it ({', '.join(sorted(contexts))}{by}) but it isn't in root-surface.allow "
                f"(add: root {rel} {','.join(sorted(contexts))} -- <why>)")
    else:
        said = set(entry["fields"][0].split(",")) if entry["fields"] else set()
        if said - CONTEXTS:
            problem(f"{entry['where']}: '{','.join(sorted(said - CONTEXTS))}' is not one of {', '.join(sorted(CONTEXTS))}")
        elif said != contexts:
            problem(f"{entry['where']}: listed as run by {','.join(sorted(said))}, but root runs it by "
                    f"{','.join(sorted(contexts))}")
        for f in entry["fields"][1:]:
            if f not in FLAGS and not f.startswith("env:"):
                problem(f"{entry['where']}: unknown flag {f}")
    if rel in exec_paths and "pkexec" not in contexts:
        pass
    check_script(rel, contexts, entry)

for rel in sorted(r for r in installed if r in programs_in_root_dirs):
    entry = allow.get(("sourced", rel))
    if entry:
        entry["used"] = True

# ------------------------------------------------------- machine migrations

for name in sorted(os.listdir(machine)) if os.path.isdir(machine) else []:
    if not name.endswith(".sh"):
        continue
    if not listed("migration", name):
        problem(f"migration {name}: not in root-surface.allow (add: migration {name} -- <why>; "
                "karchy update runs it as root)")
    path = os.path.join(machine, name)
    with open(path, encoding="utf-8") as f:
        text = f.read()
    for line in code_lines(text):
        if re.search(EVAL, line):
            problem(f"migration {name}: eval: {line.strip()}")
        for var in USER_ENV.findall(line):
            if var not in ("KARCHY_PATH",):
                problem(f"migration {name}: reads ${var}: {line.strip()}")
    if SHELLCHECK:
        out = subprocess.run([SHELLCHECK, "-x", "-S", "style", "-e", SHELLCHECK_SKIP, "-f", "gcc", "-s", "bash", path],
                             capture_output=True, text=True).stdout
        for line in out.splitlines():
            problem(f"shellcheck {line.replace(tree + '/', '')}")

# -------------------------------------------- callers of pkexec and sudo

for sub in ("bin", "shell", "system", "install", "default", "addons", "migrations"):
    base = os.path.join(tree, sub)
    for dirpath, _, filenames in os.walk(base):
        for name in filenames:
            p = os.path.join(dirpath, name)
            if os.path.islink(p):
                continue
            try:
                with open(p, encoding="utf-8") as f:
                    text = f.read()
            except (UnicodeDecodeError, OSError):
                continue
            for number, line in enumerate(text.splitlines(), 1):
                if line.strip().startswith(("#", "//")):
                    continue
                found = re.search(r"\b(pkexec|sudo)\b(?:\s+-[-\w]+(?:\s+\S+)?)*?[\s\"',]+(\$\{?(?:KARCHY_PATH|HOME|PWD|XDG_\w+)"
                                  r"|~/|\./|\.\./|/home/|/tmp/)", line)
                if found:
                    problem(f"{os.path.relpath(p, tree)}:{number}: {found.group(1)} runs a program from a checkout, a home "
                            f"or /tmp as root (D-50): {line.strip()}")

# -------------------------------------------------------------- leftovers

for key, entry in allow.items():
    if not entry["used"]:
        problem(f"{entry['where']}: {' '.join(key)} is listed but nothing installs or runs it; take the line out")

shutil.rmtree(work, ignore_errors=True)
for p in problems:
    print(f"FAIL {p}")
if problems:
    print(f"root-surface: {len(problems)} problem(s)")
    sys.exit(1)
print(f"root-surface: {len(actions)} polkit actions, {len(rule_files)} rules, {len(runs)} programs root runs; "
      "all as listed")
