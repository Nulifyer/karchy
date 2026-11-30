# The screen locks when someone switches from this session to another
# console or another person's desktop, and when logind asks
# (karchy-session-lock-watch.service, D-198). It starts with every session
# from the package; this starts it in the session that ran the update, so it
# works before the next login.
if systemctl --user daemon-reload 2>/dev/null; then
  systemctl --user start karchy-session-lock-watch.service 2>/dev/null || true
fi
