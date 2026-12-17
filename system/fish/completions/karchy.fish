# Tab completion for `karchy`. karchy itself says what can follow the words
# typed (`karchy commands --complete`, bin/karchy): its groups and commands
# with what each does, a command's arguments, and the names a command takes
# (themes, fonts, icons). Where it offers nothing the word is free text, and
# fish completes a file there as it does for any command.
function __karchy_complete
    set -l typed (commandline -opc)
    set -g __karchy_completions (command karchy commands --complete $typed[2..] (commandline -ct) 2>/dev/null)
    test (count $__karchy_completions) -gt 0
end

complete -c karchy -n __karchy_complete -f -a '$__karchy_completions'
