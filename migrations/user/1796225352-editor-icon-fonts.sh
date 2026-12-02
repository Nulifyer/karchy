# VS Code and T3 Code are Chromium, which shows a Nerd Font icon, karchy's
# mark or karchy's apps' icons only from a font they name (D-242). Rebuild
# karchy's VS Code extension, which now gives editor.fontFamily its default,
# and name the icon fonts in T3 Code's code and terminal fonts where neither
# is set. Both leave a person's own font choices alone.
if command -v karchy-theme-set-vscode >/dev/null; then
  karchy-theme-set-vscode || true
fi
if command -v karchy-theme-set-t3code >/dev/null; then
  karchy-theme-set-t3code || true
fi
