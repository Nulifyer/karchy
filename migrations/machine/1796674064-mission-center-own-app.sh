# Mission Center is one package now that karchy installs nethogs itself, for
# Task manager (D-351): its Quick install entry no longer has a
# karchy-app-mission-center package (D-150). A computer that has that package
# keeps Mission Center as the person's own app, installed explicitly, and the
# empty package goes; nethogs stays, as karchy-task-manager's dependency. It
# changes nothing when the package isn't installed.
pacman -Qq karchy-app-mission-center >/dev/null 2>&1 || exit 0
if pacman -Qq mission-center >/dev/null 2>&1; then
  pacman -D --asexplicit mission-center >/dev/null
fi
pacman -R --noconfirm karchy-app-mission-center >/dev/null
