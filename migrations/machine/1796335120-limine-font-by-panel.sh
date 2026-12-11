# The boot menu's font is doubled only on a dense laptop panel; everywhere
# else Limine sizes it from the screen mode it runs (D-271). limine-brand
# writes its block in limine.conf again, with or without term_font_scale.
# It changes nothing when the block is already right. The boot menu's look is
# cosmetic, as the installer treats it: a computer whose limine.conf can't be
# found or locked keeps its menu as it was, and the update goes on, instead of
# failing this migration at every update.
[[ -x /usr/lib/karchy/limine-brand ]] || exit 0
/usr/lib/karchy/limine-brand || echo "The boot menu's font wasn't changed; it keeps its size." >&2
exit 0
