#!/usr/bin/env python3
"""Starts a browser, an editor or an office program an app on an agent's screen
opened (a link, a file), with the screen's own profile for it."""

import os
import sys
from pathlib import Path

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import apps

argv, _ = apps.prepare(sys.argv[1:], os.environ, Path(os.environ["TMPDIR"]).resolve().parent / "profiles")
os.execvp(argv[0], argv)
