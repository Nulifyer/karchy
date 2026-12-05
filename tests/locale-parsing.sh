#!/bin/bash
# Commands that read another program's words or figures read them the same
# when the session's language is German (D-343): the program is run in the C
# locale, or its machine-readable form is read. The programs here are
# stand-ins that answer as the real ones do in each locale (gettext's order:
# LC_ALL, then LC_MESSAGES, then LANG; figures by LC_ALL, then LC_NUMERIC,
# then LANG), so the test needs no German locale on the machine.
# NetworkManager's join errors are in tests/network-join.sh, which runs the
# same way.
#   tests/locale-parsing.sh
set -u
root=$(cd "$(dirname "$0")/.." && pwd)
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
pass=0 failed=0
is() {
  if [[ $2 == "$3" ]]; then echo "ok   $1"; pass=$((pass + 1))
  else echo "FAIL $1: '$2', expected '$3'"; failed=$((failed + 1)); fi
}
has() {
  if grep -qF -- "$3" <<<"$2"; then echo "ok   $1"; pass=$((pass + 1))
  else echo "FAIL $1: no '$3' in:"; sed 's/^/     /' <<<"$2"; failed=$((failed + 1)); fi
}

mkdir -p "$t/bin" "$t/config" "$t/power_supply"
cat >"$t/bin/locale-of" <<'S'
#!/bin/bash
# locale-of messages|numeric: the locale a program would use for it.
case $1 in
  messages) echo "${LC_ALL:-${LC_MESSAGES:-${LANG:-C}}}" ;;
  numeric) echo "${LC_ALL:-${LC_NUMERIC:-${LANG:-C}}}" ;;
esac
S
# UPower writes its figures with the locale's decimal sign.
cat >"$t/bin/upower" <<'S'
#!/bin/bash
case $1 in
  -e) echo /org/freedesktop/UPower/devices/battery_BAT0 ;;
  -i)
    n() { if [[ $(locale-of numeric) == de_* ]]; then echo "${1/./,}"; else echo "$1"; fi; }
    cat <<EOF
  native-path:          BAT0
  power supply:         yes
  battery
    state:               discharging
    energy:              $(n 30.5) Wh
    energy-full:         $(n 61.0) Wh
    energy-rate:         $(n 12.2) W
    percentage:          50%
    time to empty:       $(n 2.5) hours
EOF
    ;;
esac
S
# pacman's messages are translated ("[Ignoriert]", "benötigt von").
cat >"$t/bin/pacman" <<'S'
#!/bin/bash
german() { [[ $(locale-of messages) == de_* ]]; }
case "$*" in
  -Qu)
    echo "a 1-1 -> 2-1"
    if german; then echo "b 1-1 -> 2-1 [Ignoriert]"; else echo "b 1-1 -> 2-1 [ignored]"; fi
    ;;
  "-Qq qemu-desktop edk2-ovmf swtpm spice-gtk") echo qemu-desktop ;;
  "-Rs --print qemu-desktop")
    if german; then
      echo "Fehler: Vorgang konnte nicht vorbereitet werden (Kann Abhängigkeiten nicht erfüllen)" >&2
      echo ":: Entfernen von qemu-desktop verletzt Abhängigkeit »qemu-desktop«, benötigt von gnome-boxes" >&2
    else
      echo "error: failed to prepare transaction (could not satisfy dependencies)" >&2
      echo ":: removing qemu-desktop breaks dependency 'qemu-desktop' required by gnome-boxes" >&2
    fi
    exit 1
    ;;
  *) echo "pacman stand-in: unexpected $*" >&2; exit 2 ;;
esac
S
printf '#!/bin/bash\necho "[]"\n' >"$t/bin/karchy-vm"
printf '#!/bin/bash\nexit 0\n' >"$t/bin/karchy-shell"
chmod +x "$t/bin/"*

# Each command runs in the session as it is in German: LANG only, as
# karchy-language sets it.
export PATH=$t/bin:$root/bin:$PATH KARCHY_PATH=$root XDG_CONFIG_HOME=$t/config HOME=$t
unset LC_ALL LC_MESSAGES LC_NUMERIC
de() { LANG=de_DE.UTF-8 "$@"; }

# karchy-battery-status: the draw and the time left from UPower's figures.
out=$(KARCHY_POWER_SUPPLY_PATH=$t/power_supply KARCHY_CHARGE_LIMIT_RECORD=$t/none de karchy-battery-status --shell)
has "battery: the draw keeps its decimal" "$out" $'rate\t12.2W'
has "battery: the time left is the energy over the draw (2 h 30 min)" "$out" $'time\t2h 30m'

# karchy-pkg-install-failed: an ignored update isn't one waiting.
out=$(de karchy-pkg-install-failed)
has "pending updates: the ignored one isn't counted" "$out" "1 package has an update waiting"

# karchy-feature-vms remove: what still needs a package is named.
out=$(de karchy-feature-vms remove 2>&1)
has "feature removal: the package that needs it is named" "$out" "required by gnome-boxes"
# karchy's own words are the person's language's (English here, from the
# catalog), whatever LANG says.
has "feature removal: says what it does" "$out" "Removing virtual machines."
has "feature removal: says nothing changed" "$out" "Remove that package first, then try again. Nothing was changed."

echo "locale-parsing: $pass passed, $failed failed"
((failed == 0))
