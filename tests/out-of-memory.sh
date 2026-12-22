#!/bin/bash
# What karchy does when the computer runs out of memory.
#
# The notification: karchy-memory-watch runs for real against a stand-in
# journal (the records systemd writes for a kill by systemd-oomd and for one
# by the kernel's out-of-memory killer), a stand-in systemctl and a stand-in
# notification command; made-up desktop entries name the apps.
#
# The rules: the drop-ins are read as the package installs them, and by
# systemd-analyze where it is installed. Apps are ended on memory pressure
# and not for the swap they hold; up to 1 GB of the desktop's memory is never
# reclaimed, on its slice and on every slice above it.
#
# Not covered: a real kill. Which app is ended when memory and swap fill, and
# that the desktop stays usable meanwhile, is a VM check
# (.agents/reference/testing-by-area.md, "Out of memory"); it is never run on
# a computer someone is using.
# Usage: tests/out-of-memory.sh [checkout]   (default: this checkout)
root=${1:-$(cd "$(dirname "$0")/.." && pwd)}
fails=0
ok() { echo "ok   $1"; }
bad() { echo "FAIL $1"; fails=1; }
check() {
  local name=$1 want=$2 got=$3
  if [[ $got == "$want" ]]; then ok "$name"; else bad "$name: got [$got], want [$want]"; fi
}

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work"/{bin,home,share/applications,system/applications}
export PATH="$work/bin:$root/bin:/usr/bin:/bin" KARCHY_PATH=$root HOME=$work/home LANG=C.UTF-8 WORK=$work
export XDG_DATA_HOME=$work/share XDG_DATA_DIRS=$work/system:$work/nowhere
unset WAYLAND_DISPLAY DISPLAY HYPRLAND_INSTANCE_SIGNATURE DBUS_SESSION_BUS_ADDRESS XDG_RUNTIME_DIR XDG_CONFIG_HOME
stub() { cat >"$work/bin/$1" && chmod 755 "$work/bin/$1"; }

# ------------------------------------------------------------ the notification

# The journal: what it was asked, then the records of $WORK/journal, and the
# end (the real one never ends).
stub journalctl <<'STUB'
#!/bin/bash
printf '%s\n' "$*" >"$WORK/asked"
cat "$WORK/journal"
STUB
# A unit named in $WORK/kept goes on without the process the kernel took.
stub systemctl <<'STUB'
#!/bin/bash
unit=${*: -1}
if grep -qxF -- "$unit" "$WORK/kept" 2>/dev/null; then
  printf 'OOMPolicy=continue\nActiveState=active\n'
else
  printf 'OOMPolicy=stop\nActiveState=inactive\n'
fi
STUB
# The notification server isn't there for the first $WORK/absent askings.
stub karchy-notifications-wait <<'STUB'
#!/bin/bash
left=$(cat "$WORK/absent" 2>/dev/null || echo 0)
((left > 0)) || exit 0
echo $((left - 1)) >"$WORK/absent"
exit 1
STUB
stub karchy-notification-send <<'STUB'
#!/bin/bash
printf '%s|' "$@" >>"$WORK/shown"
echo >>"$WORK/shown"
STUB

entry() { printf '[Desktop Entry]\nType=Application\nName=%s\nExec=true\n\n[Desktop Action new]\nName=New Window\n' "$2" >"$1"; }
entry "$work/share/applications/firefox.desktop" "Firefox"
entry "$work/system/applications/google-chrome.desktop" "Google Chrome"
entry "$work/system/applications/org.gnome.Calculator.desktop" "Calculator"
entry "$work/system/applications/org.kde.kate.desktop" "Kate"
entry "$work/system/applications/nm-applet.desktop" "Network"
entry "$work/system/applications/foot-server.desktop" "Foot Server"

oomd=d989611b15e44c9dbf31e3c81256e4ed kernel=fe6faa94e7774663a0da52717891d8ef
record() { jq -c -n --arg id "$1" --arg unit "$2" '{MESSAGE_ID: $id, USER_UNIT: $unit, _UID: "1000", MESSAGE: "…"}'; }
# What the person is shown for the journal's records: one body a line.
shown() {
  rm -f "$work/shown"
  cat >"$work/journal"
  karchy-memory-watch
  sed 's/^-u|critical|-t|0|-g|hardware.memory|Out of memory|//; s/|$//' "$work/shown" 2>/dev/null | tr '\n' '/'
}

check "systemd-oomd closed Firefox: the notification names it, and stays" \
  "-u|critical|-t|0|-g|hardware.memory|Out of memory|Firefox was closed to free memory.|" \
  "$(record $oomd 'app-Hyprland-firefox-1a2b3c4d.scope' | shown >/dev/null; cat "$work/shown")"
check "the journal is asked for this person's kills of both kinds, from now on" \
  "--follow --lines=0 --output=json _UID=$UID MESSAGE_ID=$oomd MESSAGE_ID=$kernel" "$(cat "$work/asked")"
check "the kernel's killer ended it: the same words" "Firefox was closed to free memory./" \
  "$(record $kernel 'app-Hyprland-firefox-1a2b3c4d.scope' | shown)"
check "an app id with a dash in it" "Google Chrome was closed to free memory./" \
  "$(record $oomd 'app-Hyprland-google\x2dchrome-5ab4d154.scope' | shown)"
check "an app GLib started (app-<id>-<pid>.scope)" "Calculator was closed to free memory./" \
  "$(record $oomd 'app-org.gnome.Calculator-4242.scope' | shown)"
check "an app whose entry has a longer name than its id" "Kate was closed to free memory./" \
  "$(record $oomd 'app-Hyprland-kate-00ff00ff.scope' | shown)"
check "an app started with the session (app-<id>@autostart.service)" "Network was closed to free memory./" \
  "$(record $kernel 'app-nm\x2dapplet@autostart.service' | shown)"
check "an app with no desktop entry is named by its id's last part" "Editor was closed to free memory./" \
  "$(record $oomd 'app-Hyprland-org.example.Editor-0badc0de.scope' | shown)"
check "a unit that is no app is named as it is" "test-runaway was closed to free memory./" \
  "$(record $oomd 'test-runaway.service' | shown)"
check "a unit systemd named itself has no name worth showing" "An app was closed to free memory./" \
  "$(record $kernel 'run-u12.service' | shown)"
echo foot-server.service >"$work/kept"
check "a terminal that goes on without the process the kernel took" "A process in Foot Server was ended to free memory./" \
  "$(record $kernel 'foot-server.service' | shown)"
check "…is closed all the same when systemd-oomd took it" "Foot Server was closed to free memory./" \
  "$(record $oomd 'foot-server.service' | shown)"
echo run-u7.scope >"$work/kept"
check "a unit without a name that goes on" "A process was ended to free memory./" "$(record $kernel 'run-u7.scope' | shown)"
rm "$work/kept"
check "the kernel's kill recorded for the slices above the app is not a second app" "Firefox was closed to free memory./" \
  "$({ record $kernel 'app-Hyprland-firefox-1a2b3c4d.scope'; record $kernel 'app-graphical.slice'; record $kernel 'app.slice'; } | shown)"
check "one kill recorded twice is told once, and another app's is told too" \
  "Firefox was closed to free memory./Kate was closed to free memory./" \
  "$({ record $oomd 'app-Hyprland-firefox-1a2b3c4d.scope'; record $kernel 'app-Hyprland-firefox-1a2b3c4d.scope'
       record $oomd 'app-Hyprland-kate-00ff00ff.scope'; } | shown)"
check "records that are no kill of a unit are passed over" "Kate was closed to free memory./" \
  "$({ echo 'not json'; echo '{"MESSAGE_ID":"0000","USER_UNIT":"a.service"}'; echo "{\"MESSAGE_ID\":\"$oomd\"}"
       echo "{\"MESSAGE_ID\":\"$oomd\",\"USER_UNIT\":[97,98]}"; record $oomd 'app-Hyprland-kate-00ff00ff.scope'; } | shown)"
# An app id is a name, never a way to a file: this one would reach an entry
# outside the applications folders.
entry "$work/evil.desktop" "Planted"
check "an app id that climbs out of the applications folder reads no entry" "../../evil was closed to free memory./" \
  "$(record $oomd 'app-Hyprland-..\x2f..\x2fevil-00000000.scope' | shown)"
check "a container that ran out of its own allowance is left to the Containers window" "" \
  "$({ record $kernel 'libpod-3f2a9c0d1e4b5a6f7a8b9c0d1e2f3a4b5c6d7e8f9a0b1c2d3e4f5a6b7c8d9e0f.scope'; } | shown)"
echo 1 >"$work/absent"
check "a kill while the shell restarts isn't counted as told: the next record of it is" "Firefox was closed to free memory./" \
  "$({ record $oomd 'app-Hyprland-firefox-1a2b3c4d.scope'; record $kernel 'app-Hyprland-firefox-1a2b3c4d.scope'; } | shown)"

unit=$root/default/systemd/user/karchy-memory-watch.service
check "the session's unit runs it, in the desktop's slice, and again if it ends" \
  "ExecStart=/usr/bin/karchy-memory-watch Slice=session.slice Restart=always " \
  "$(grep -E '^(ExecStart|Slice|Restart)=' "$unit" 2>/dev/null | tr '\n' ' ')"
check "every session starts it" "../karchy-memory-watch.service" \
  "$(readlink "$root/default/systemd/user/graphical-session.target.wants/karchy-memory-watch.service")"

# ------------------------------------------------------------------- the rules

# A drop-in's settings: the lines of its one section, sorted.
settings() { grep -v '^#' "$1" 2>/dev/null | grep -v '^$' | sort | tr '\n' ' '; }
user=$root/default/systemd/user system=$root/system/systemd/system
check "apps are ended on memory pressure, and not for the swap they hold" "ManagedOOMMemoryPressure=kill [Slice] " \
  "$(settings "$user/app.slice.d/10-oomd.conf")"
check "the desktop: no swap, 1 GB never reclaimed, more of the processor, out of the kills" \
  "CPUWeight=500 ManagedOOMPreference=omit MemoryMin=1G MemorySwapMax=0 [Slice] " \
  "$(settings "$user/session.slice.d/10-karchy-desktop.conf")"
check "the same floor on the slice of everyone signed in" "MemoryMin=1G [Slice] " "$(settings "$system/user.slice.d/10-karchy-memory.conf")"
check "…on each person's slice" "MemoryMin=1G [Slice] " "$(settings "$system/user-.slice.d/10-karchy-memory.conf")"
check "…and on their user manager" "MemoryMin=1G [Service] " "$(settings "$system/user@.service.d/10-karchy-memory.conf")"
pkgbuild=$root/packaging/pkgbuilds/karchy-settings/PKGBUILD
for dir in user.slice.d user-.slice.d user@.service.d; do
  check "the package installs $dir/10-karchy-memory.conf for systemd" 1 \
    "$(grep -c "\"\$pkgdir/usr/lib/systemd/system/$dir/10-karchy-memory.conf\"" "$pkgbuild")"
done
if command -v systemd-analyze >/dev/null; then
  units=$work/units
  mkdir -p "$units"
  cp -R "$system/user.slice.d" "$system/user-.slice.d" "$system/user@.service.d" "$user/app.slice.d" "$user/session.slice.d" "$units/"
  # Only karchy's memory drop-in of the user manager's: the others name units that aren't here.
  find "$units/user@.service.d" -type f ! -name 10-karchy-memory.conf -delete
  printf '[Unit]\nDescription=stand-in\n' | tee "$units/user.slice" "$units/user-1000.slice" "$units/app.slice" "$units/session.slice" >/dev/null
  # No default dependencies: an older systemd (255, on a CI runner) looks for
  # sysinit.target among these stand-ins and complains that it isn't there.
  printf '[Unit]\nDefaultDependencies=no\n[Service]\nExecStart=/usr/bin/true\n' >"$units/user@.service"
  mkdir -p "$work/run"
  complaints() {
    SYSTEMD_UNIT_PATH=$units XDG_RUNTIME_DIR=$work/run systemd-analyze "$@" --man=no 2>&1 |
      grep -i 'Memory\|ManagedOOM\|CPUWeight\|karchy\|Failed to'
  }
  check "systemd reads the system's three without a complaint" "" \
    "$(complaints verify "$units/user.slice" "$units/user-1000.slice" "$units/user@.service")"
  check "…and the user manager's two" "" "$(complaints --user verify "$units/app.slice" "$units/session.slice")"
  cp "$unit" "$units/"
  # Only what systemd says of the file's own lines: the program and the
  # targets it names aren't here.
  check "…and the notification's unit" "" \
    "$(SYSTEMD_UNIT_PATH=$units XDG_RUNTIME_DIR=$work/run systemd-analyze --user verify --man=no "$units/karchy-memory-watch.service" 2>&1 |
      grep -E 'karchy-memory-watch\.service:[0-9]+:')"
fi

exit $fails
