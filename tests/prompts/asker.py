#!/usr/bin/env python3
"""A program that asks the shell's prompt service for two passwords on one
connection, for tests/prompts-card.sh: it reads the first answer, holds the
connection for a while, as a program does that has more to ask or is slow to
let go, then asks again and closes. Prints each answer as "ANSWER <line>".

Usage: asker.py <runtime dir> <seconds held>
"""
import json
import os
import socket
import sys
import time

path = os.path.join(sys.argv[1], "karchy-prompt.sock")
held = float(sys.argv[2])
for _ in range(100):
    if os.path.exists(path):
        break
    time.sleep(0.1)

sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
sock.connect(path)
lines = sock.makefile("rb")


def ask(text):
    sock.sendall((json.dumps({"kind": "password", "text": text}) + "\n").encode())
    print("ANSWER", lines.readline().decode().strip(), flush=True)


ask("Unlock the Login keyring")
time.sleep(held)
ask("Unlock the SSH key")
sock.close()
