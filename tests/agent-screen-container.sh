#!/bin/bash
# karchy agent screen (D-367) with the real sway, apps and systemd user
# manager, in a container of its own: a screen started wrong could take the
# X11 display of the desktop it runs beside, so this never runs on one.
# tests/agent-screen/suite.py says what is checked.
#
# Needs podman (rootless) and, the first time, the network: about 1 GB of
# packages into the image localhost/karchy-agent-screen-test. Run on a push
# that changes the screens' code (checks.yml, tools/push-range).
# Usage: tests/agent-screen-container.sh [--keep] [part...]
#   --keep   leave the container running, to look around in it
set -euo pipefail
root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
command -v podman >/dev/null || { echo "agent-screen-container: missing podman (pacman -S podman)" >&2; exit 1; }
# tools/checks gives each job a new home folder; the image is kept outside it.
[[ -z ${CHECKS_IMAGES:-} ]] || podman() { command podman --root "$CHECKS_IMAGES" --runroot "/tmp/karchy-checks-podman-$UID" "$@"; }
keep=
if [[ ${1:-} == --keep ]]; then keep=1; shift; fi

base=$(sed -n 's/^FROM //p' "$root/packaging/container/Containerfile")
recipe="FROM $base
RUN pacman -Syu --noconfirm --needed sway xorg-xwayland at-spi2-core python-gobject grim imagemagick libxkbcommon dbus fuse3 \
  gtk3 gtk4 libadwaita qt6-declarative qt6-wayland xdg-desktop-portal-gtk foot noto-fonts adwaita-icon-theme tesseract \
  tesseract-data-eng ffmpeg jq git procps-ng gsettings-desktop-schemas gcc make pkgconf wlr-protocols && pacman -Scc --noconfirm
RUN useradd -m u && mkdir -p /var/lib/systemd/linger && touch /var/lib/systemd/linger/u && \
  systemctl mask systemd-firstboot systemd-homed getty@ console-getty systemd-networkd systemd-resolved
CMD [\"/sbin/init\"]"
image=localhost/karchy-agent-screen-test:$(sha256sum <<<"$recipe" | cut -c1-12)
if ! podman image exists "$image"; then
  echo "agent-screen-container: making $image"
  for old in $(podman images --quiet localhost/karchy-agent-screen-test); do podman rmi --force "$old" >/dev/null 2>&1 || true; done
  podman build --quiet --tag "$image" - <<<"$recipe" >/dev/null
fi

name=karchy-agent-screen-test-$$
cleanup() { [[ -n $keep ]] && echo "left running: podman exec -it $name bash" || podman rm --force --volumes --time 0 "$name" >/dev/null 2>&1 || true; }
trap cleanup EXIT
# sway's binary carries cap_sys_nice, and the document portal mounts with fuse.
# The home is a volume: a screen's copy of the settings is an overlay, which
# can't keep its changes on the container's own.
podman run --quiet --detach --name "$name" --systemd=always --pids-limit=-1 --cap-add sys_nice,sys_admin --device /dev/fuse \
  --shm-size 1g --volume "$root:/repo:ro" --volume /home/u "$image" >/dev/null
for _ in {1..100}; do
  podman exec "$name" test -S /run/user/1000/bus 2>/dev/null && break
  sleep 0.2
done
# The recorder as its package installs it (packaging/pkgbuilds/karchy-agent-screen).
podman exec "$name" sh -c 'make -s -C /repo/native/agent-screen BUILD=/tmp/recorder && install -Dm755 /tmp/recorder/recorder /usr/lib/karchy-agent-screen/recorder'
podman exec --user u --workdir /home/u --env HOME=/home/u --env XDG_RUNTIME_DIR=/run/user/1000 \
  --env DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus --env KARCHY_PATH=/repo --env LANG=C.UTF-8 \
  --env PATH=/repo/bin:/usr/bin --env T3CODE_THREAD_ID=chat-one "$name" python3 /repo/tests/agent-screen/suite.py "$@"
