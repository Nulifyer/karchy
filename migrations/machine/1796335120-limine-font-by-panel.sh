# The boot menu's font is doubled only on a dense laptop panel; everywhere
# else Limine sizes it from the screen mode it runs (D-271). limine-brand
# writes its block in limine.conf again, with or without term_font_scale.
# It changes nothing when the block is already right.
[[ -x /usr/lib/karchy/limine-brand ]] || exit 0
/usr/lib/karchy/limine-brand
