# Twelve themes read better in VS Code: each sets its own code colours where its
# palette made keywords, functions, strings or operators hard to read, and
# nulifyer, last-horizon, solitude and white have new bright or orange colours.
# Someone using one of them has it applied again, so its files are rendered
# from the new colours. Other themes are left as they are.
#
# stdin is not the terminal, so the browser's part of a theme change can't
# stop to ask for a password while this output goes to a log.
theme=$(cat "$HOME/.local/state/karchy/current/theme.name" 2>/dev/null) || exit 0
case $theme in
  catppuccin-latte | flexoki-light | kanagawa | last-horizon | lumon | lupine | matte-black | miasma | nord | nulifyer | retro-82 | rose-pine | solitude | white)
    karchy-theme-refresh </dev/null
    ;;
esac
