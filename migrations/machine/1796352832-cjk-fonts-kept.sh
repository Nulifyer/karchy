# Chinese, Japanese and Korean fonts (noto-fonts-cjk) are no longer part of
# karchy's desktop: fresh installs don't get them, and they are a Quick
# install entry (D-325). A computer that has them keeps them as the person's
# own app, installed explicitly, so no clean-up of unneeded packages takes
# them. It changes nothing when they aren't installed or are explicit already.
pacman -Qq noto-fonts-cjk >/dev/null 2>&1 || exit 0
[[ -z $(pacman -Qqe noto-fonts-cjk 2>/dev/null) ]] || exit 0
pacman -D --asexplicit noto-fonts-cjk >/dev/null
