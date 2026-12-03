# karchy prompt colors from the current theme (default/themed/fish.fish.tpl),
# read by karchy's fish_prompt on every prompt so a theme switch shows at once.
# Fish runs this file, so each value is quoted: unquoted, a colors.toml value
# such as "(command)" from a theme's repository would run at every prompt.
# karchy-theme-color keeps quotes and backslashes out of values.
set -g karchy_prompt_path '{{ orange_strip }}'
set -g karchy_prompt_git '{{ green_strip }}'
set -g karchy_prompt_user '{{ yellow_strip }}'
set -g karchy_prompt_muted '{{ muted_strip }}'
set -g karchy_prompt_error '{{ red_strip }}'
