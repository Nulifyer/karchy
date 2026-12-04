#!/bin/bash
# Chinese, Japanese and Korean typing (D-344): karchy-input-method (each
# person's input method list follows their first keyboard layout; fcitx5
# started and stopped), karchy-theme-set-fcitx5 (the candidate window's
# theme link, gone with fcitx5), karchy-feature-input-cjk (what Quick install
# runs), and the karchy-input-cjk package's files: the session's
# environment, fcitx5's keys (Alt+` to the next input method; Ctrl+Space
# left to the apps), and no karchy binding on Alt+`.
# Usage: tests/input-cjk.sh
#
# Changes nothing on the machine: a made-up home, and recorded stand-ins for
# hyprctl, systemctl, busctl, pkill, sudo, pacman and the
# notifications. fcitx5 counts as installed while $sandbox/bin/fcitx5 is
# there.
set -u
root=$(cd "$(dirname "$0")/.." && pwd)
command -v jq >/dev/null || { echo "input-cjk: jq is needed"; exit 2; }

sandbox=$(mktemp -d)
trap 'rm -rf "$sandbox"' EXIT
mkdir -p "$sandbox/bin" "$sandbox/home"
export HOME=$sandbox/home XDG_CONFIG_HOME=$sandbox/home/.config XDG_DATA_HOME=$sandbox/home/.local/share
export PATH=$sandbox/bin:$root/bin:$PATH
# The checkout's catalogs, whatever this machine runs.
export KARCHY_PATH=$root
log=$sandbox/log
stub() { cat >"$sandbox/bin/$1" && chmod 755 "$sandbox/bin/$1"; }
# hyprctl answers the layouts in $sandbox/layout ("de,ru|nodeadkeys,"), or
# fails as outside a session.
stub hyprctl <<STUB
#!/bin/bash
[[ -r $sandbox/layout ]] || exit 1
IFS='|' read -r layout variant <"$sandbox/layout"
case "\$3" in
  input:kb_layout) jq -n --arg s "\$layout" '{str: \$s}' ;;
  input:kb_variant) jq -n --arg s "\$variant" '{str: \$s}' ;;
esac
STUB
# systemctl: is-active answers from $sandbox/active.
stub systemctl <<STUB
#!/bin/bash
echo "systemctl \$*" >>"$log"
[[ \$* == *is-active* ]] && { [[ -e $sandbox/active ]]; exit; }
exit 0
STUB
for name in busctl pkill karchy-notification-send karchy-pkg-install-failed; do
  printf '#!/bin/bash\necho "%s $*" >>"%s"\n' "$name" "$log" | stub "$name"
done
printf '#!/bin/bash\n"$@"\n' | stub sudo
fcitx5_on() { printf '#!/bin/bash\n' | stub fcitx5; }
fcitx5_off() { rm -f "$sandbox/bin/fcitx5"; }

pass=0 failed=0
check() { # check <what> <command>...
  local what=$1
  shift
  if "$@" >/dev/null 2>&1; then pass=$((pass + 1)); return; fi
  echo "FAIL: $what"
  failed=$((failed + 1))
}
logged() { grep -qxF -- "$1" "$log"; }
method=$root/bin/karchy-input-method
profile=$XDG_CONFIG_HOME/fcitx5/profile
theme=$XDG_DATA_HOME/fcitx5/themes/karchy
# The profile's input methods, in order: "keyboard-de-nodeadkeys pinyin…".
items() { sed -n 's/^Name=\(.*\)/\1/p' "$profile" | grep -vx Default | tr '\n' ' ' | sed 's/ $//'; }

# ---------------------------------------------------------------- prepare
fcitx5_on
echo 'de,ru|nodeadkeys,' >"$sandbox/layout"
check "prepare runs" "$method" prepare
check "a new list starts with the first layout, then Chinese, Japanese and Korean" \
  test "$(items)" = "keyboard-de-nodeadkeys pinyin mozc hangul"
check "...in fcitx5's names" grep -qx 'Default Layout=de-nodeadkeys' "$profile"
check "...Pinyin first when switching" grep -qx 'DefaultIM=pinyin' "$profile"
check "...Hangul on the US keys" bash -c "grep -A2 -x 'Name=hangul' '$profile' | grep -qx 'Layout=us'"
check "the candidate window takes the theme" test "$(readlink "$theme/theme.conf")" = "$HOME/.local/state/karchy/current/theme/fcitx5-theme.conf"
check "...and a running fcitx5 is told" logged "busctl --user --auto-start=no call org.fcitx.Fcitx5 /controller org.fcitx.Fcitx.Controller1 ReloadAddonConfig s classicui"

# The person's own changes stay; only the keyboard follows the layout.
printf '\n[Groups/0/Items/4]\nName=keyboard-ru\nLayout=\n' >>"$profile"
sed -i 's/^DefaultIM=pinyin$/DefaultIM=mozc/' "$profile"
echo 'us|' >"$sandbox/layout"
check "prepare after the layout changed" "$method" prepare
check "the first keyboard follows, the rest is the person's" test "$(items)" = "keyboard-us pinyin mozc hangul keyboard-ru"
check "...as does the group's layout" grep -qx 'Default Layout=us' "$profile"
check "...and their choice of input method" grep -qx 'DefaultIM=mozc' "$profile"
before=$(stat -c %Y.%i "$profile")
check "nothing to change" "$method" prepare
check "...writes nothing" test "$(stat -c %Y.%i "$profile")" = "$before"

# Outside a session: the person's layouts file, then the install's.
rm -f "$sandbox/layout" "$profile"
mkdir -p "$XDG_CONFIG_HOME/karchy"
printf '# Keyboard layouts\nXKBLAYOUT=fr,us\nXKBVARIANT=azerty,\n' >"$XDG_CONFIG_HOME/karchy/keyboard-layouts"
check "prepare without Hyprland" "$method" prepare
check "uses the person's layouts file" test "$(items)" = "keyboard-fr-azerty pinyin mozc hangul"
printf 'XKBLAYOUT=../etc\n' >"$XDG_CONFIG_HOME/karchy/keyboard-layouts"
rm -f "$profile"
check "a layout that isn't one" "$method" prepare
check "...is US" test "$(items)" = "keyboard-us pinyin mozc hangul"

# ---------------------------------------------------------------- layout
: >"$log"
check "layout with fcitx5 stopped" "$method" layout
check "...starts nothing" bash -c "! grep -q 'restart' '$log'"
touch "$sandbox/active"
check "layout with fcitx5 running" "$method" layout
check "...starts it again, so prepare runs" logged "systemctl --user restart app-org.fcitx.Fcitx5@autostart.service"

# ---------------------------------------------------------------- start
: >"$log"
check "start" "$method" start
check "...makes fcitx5's unit from its autostart entry" logged "systemctl --user daemon-reload"
check "...gives apps opened from now on its modules" logged "systemctl --user set-environment QT_IM_MODULE=fcitx XMODIFIERS=@im=fcitx"
check "...starts it" logged "systemctl --user start app-org.fcitx.Fcitx5@autostart.service"

# ---------------------------------------------------------------- stop
fcitx5_off
mkdir -p "$XDG_DATA_HOME/fcitx5/pinyin"
touch "$XDG_DATA_HOME/fcitx5/pinyin/user.dict"
: >"$log"
check "stop once fcitx5 is gone" "$method" stop
check "...stops it" logged "systemctl --user stop app-org.fcitx.Fcitx5@autostart.service"
check "...and one started by hand" grep -q '^pkill -u [0-9]* -x fcitx5$' "$log"
check "...takes the modules back" logged "systemctl --user unset-environment QT_IM_MODULE XMODIFIERS"
check "...and the theme link" test ! -e "$theme"
check "...keeps what the engines learned" test -e "$XDG_DATA_HOME/fcitx5/pinyin/user.dict"
check "...and the person's list" test -s "$profile"
rm -rf "$XDG_DATA_HOME/fcitx5/pinyin"
fcitx5_on
"$method" prepare >/dev/null 2>&1
fcitx5_off
check "with nothing else there" karchy-theme-set-fcitx5
check "...fcitx5's data folder goes too" test ! -e "$XDG_DATA_HOME/fcitx5"
check "a theme change without fcitx5" karchy-theme-set-fcitx5
check "...makes nothing" test ! -e "$XDG_DATA_HOME/fcitx5"
check "start without fcitx5 is refused" bash -c "! '$method' start"

# ---------------------------------------------------------------- the feature
feature=$root/bin/karchy-feature-input-cjk
# pacman: -Q answers from $sandbox/installed; -Rs --print fails while
# $sandbox/needed exists.
stub pacman <<STUB
#!/bin/bash
echo "pacman \$*" >>"$log"
[[ \$1 == --color ]] && shift 2
case "\$1" in
  -Q) [[ -e $sandbox/installed ]] ;;
  -Rs) [[ ! -e $sandbox/needed ]] || { echo ":: removing karchy-input-cjk breaks dependency 'karchy-input-cjk' required by something-else"; exit 1; } ;;
  -S) touch $sandbox/installed; printf '#!/bin/bash\n' >"$sandbox/bin/fcitx5"; chmod +x "$sandbox/bin/fcitx5" ;;
  -Rns) rm -f $sandbox/installed $sandbox/bin/fcitx5 ;;
esac
STUB
rm -f "$sandbox/active"
check "status before" test "$("$feature" status)" = available
: >"$log"
check "install" "$feature" install
check "...installs the package" grep -q "^pacman --color auto -S --needed --noconfirm karchy-input-cjk$" "$log"
check "...starts fcitx5" logged "systemctl --user start app-org.fcitx.Fcitx5@autostart.service"
check "...says so" grep -q "^karchy-notification-send -g language Chinese, Japanese and Korean typing added" "$log"
check "status after" test "$("$feature" status)" = installed
touch "$sandbox/needed"
: >"$log"
check "remove while another package needs it is refused" bash -c "! '$feature' remove"
check "...and changes nothing" bash -c "! grep -q -- '-Rns' '$log' && test -e '$sandbox/installed'"
rm -f "$sandbox/needed"
: >"$log"
check "remove" "$feature" remove
check "...the package, and with -s what came with it that nothing else needs" \
  grep -q "^pacman --color auto -Rns --noconfirm karchy-input-cjk$" "$log"
check "...stops fcitx5" logged "systemctl --user stop app-org.fcitx.Fcitx5@autostart.service"
check "status after removing" test "$("$feature" status)" = available

# ---------------------------------------------------------------- the package
pkgdir=$sandbox/pkg
(
  cd "$root/packaging/pkgbuilds/karchy-input-cjk" || exit 1
  # shellcheck disable=SC1091
  source ./PKGBUILD && pkgdir=$pkgdir srcdir=$PWD package
) >/dev/null 2>&1
check "the package's files" test -f "$pkgdir/usr/share/uwsm/env.d/50-karchy-input-cjk" -a -f "$pkgdir/etc/xdg/fcitx5/config" \
  -a -f "$pkgdir/etc/xdg/fcitx5/conf/classicui.conf" -a -f "$pkgdir/etc/xdg/fcitx5/conf/clipboard.conf" \
  -a -f "$pkgdir/etc/xdg/fcitx5/conf/unicode.conf" -a -f "$pkgdir/usr/lib/systemd/user/app-org.fcitx.Fcitx5@autostart.service.d/karchy.conf"
env_file=$pkgdir/usr/share/uwsm/env.d/50-karchy-input-cjk
check "the session's environment: Qt and X11 apps reach fcitx5" \
  test "$(env -i sh -c ". '$env_file'; echo \"\$QT_IM_MODULE \$XMODIFIERS \${GTK_IM_MODULE-unset}\"")" = "fcitx @im=fcitx unset"
check "the drop-in prepares before fcitx5 starts, as the person" \
  grep -qx 'ExecStartPre=-/usr/bin/karchy-input-method prepare' "$pkgdir/usr/lib/systemd/user/app-org.fcitx.Fcitx5@autostart.service.d/karchy.conf"
keys() { awk -v s="[Hotkey/$1]" '$0 == s {on = 1; next} /^\[/ {on = 0} on && /=/ {sub(/^[0-9]+=/, ""); print}' "$pkgdir/etc/xdg/fcitx5/config" | tr '\n' ' '; }
check "Alt+\` goes to the next input method" test "$(keys EnumerateForwardKeys)" = "Alt+grave "
check "...the keyboard included" grep -qx 'EnumerateSkipFirst=False' "$pkgdir/etc/xdg/fcitx5/config"
check "the Japanese and Korean keys turn it on and off" test "$(keys TriggerKeys)" = "Zenkaku_Hankaku Hangul "
check "...not Ctrl+Space" bash -c "! grep -qi 'control+space' '$pkgdir/etc/xdg/fcitx5/config'"
check "fcitx5's group keys (Super+Space) are off" test "$(keys EnumerateGroupForwardKeys)$(keys EnumerateGroupBackwardKeys)" = ""
# The keys of a section of an add-on's file in /etc/xdg/fcitx5/conf.
addon_keys() { awk -v s="[$2]" '$0 == s {on = 1; next} /^\[/ {on = 0} on && /=/ {sub(/^[0-9]+=/, ""); print}' "$pkgdir/etc/xdg/fcitx5/conf/$1.conf" | tr '\n' ' '; }
check "fcitx5's clipboard pop-up takes no key: Ctrl+; stays the apps'" test "$(addon_keys clipboard TriggerKey)" = ""
check "...nor its character search: Ctrl+Alt+Shift+U stays the apps'" test "$(addon_keys unicode TriggerKey)" = ""
check "...and Ctrl+Shift+U types a character by its code, as in GTK apps" test "$(addon_keys unicode DirectUnicodeMode)" = "Control+Shift+U "
check "the candidate window is the theme's" grep -qx 'Theme=karchy' "$pkgdir/etc/xdg/fcitx5/conf/classicui.conf"
# karchy binds no Alt+` of its own (Super+` is the drop-down terminal).
check "no karchy binding on Alt+\`" bash -c "! grep -rhiE 'bind\\(\"[^\"]*ALT[^\"]*grave' '$root/karchy/hypr' '$root/default/hypr'"

echo "input-cjk: $pass passed, $failed failed"
((failed == 0))
