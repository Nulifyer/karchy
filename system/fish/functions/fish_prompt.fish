# karchy's fish prompt (components.md): karchy's mark, user@host, the folder,
# the git branch (or short commit when detached), and a › that turns red when
# the last command failed. Earlier prompts collapse to the ›, so scrollback
# shows commands, not prompts. Colors follow the current theme, also on a
# prompt already drawn. A fish_prompt.fish in ~/.config/fish/functions
# replaces this one.
function fish_prompt
    set -l last_status $status
    # fish redraws an accepted command's prompt with --final-rendering.
    set -g fish_transient_prompt 1

    # Colours are the terminal's palette, which karchy's terminals take from
    # the theme and change in place on a theme switch, so a prompt already on
    # the screen follows it: yellow, green, red, bright black (the theme's
    # muted) and slot 208, the theme's orange (default/themed/foot.ini.tpl).
    set -l path_color (printf '\e[38;5;208m')

    # The mark is U+100000 in karchy Symbols (the karchy package), which
    # fontconfig finds whatever the text font is. The console's font has
    # neither it nor the Nerd Font icons.
    set -l logo 􀀀' '
    set -l branch_icon ' '
    set -l end 
    if test "$TERM" = linux
        set logo ''
        set branch_icon ''
        set end '>'
    end

    if contains -- --final-rendering $argv
        set_color brblack
        echo -n "$end "
        set_color normal
        return
    end

    set_color brblack
    echo -n $logo
    set_color yellow
    echo -n (whoami)@(prompt_hostname)' '
    echo -n $path_color
    echo -n (prompt_pwd)' '

    set -l branch (command git symbolic-ref --quiet --short HEAD 2>/dev/null; or command git rev-parse --short HEAD 2>/dev/null)
    if test -n "$branch"
        set_color green
        echo -n "$branch_icon$branch "
    end

    if test $last_status -eq 0
        set_color green
    else
        set_color red
    end
    echo -n "$end "
    set_color normal
end
