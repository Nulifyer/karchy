# OpenCode and Codex get karchy's theme to pick (D-355). The current theme is
# applied again where either is there, so its new templates are rendered and
# the two files written; a person without them is left alone.
#
# stdin is not the terminal, so the browser's part of a theme change can't
# stop to ask for a password while this output goes to a log.
opencode_config=${XDG_CONFIG_HOME:-$HOME/.config}/opencode
codex_home=${CODEX_HOME:-$HOME/.codex}
if [[ -d $opencode_config || -d $codex_home ]] || command -v opencode >/dev/null || command -v codex >/dev/null; then
  karchy-theme-refresh </dev/null
fi
