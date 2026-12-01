# Agent skills (D-222): karchy-agent-skills runs when ~/.agents/skills gains
# or loses a skill, when a Hermes profile is made, and when Antigravity's,
# Kiro's or Hermes' config folder appears. The watches start with every
# session from the package; this starts them in the session that ran the
# update, so they work before the next login.
if systemctl --user daemon-reload 2>/dev/null; then
  systemctl --user restart karchy-agent-skills.path 2>/dev/null || true
  systemctl --user start karchy-agent-skills-agent@gemini-config.path \
    karchy-agent-skills-agent@kiro.path karchy-agent-skills-agent@hermes.path 2>/dev/null || true
fi
