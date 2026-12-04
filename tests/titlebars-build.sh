#!/bin/bash
# The titlebars plugin's build on the machine (D-227), without root, cmake or
# Hyprland: packaging/pkgbuilds/karchy-hyprland-titlebars/titlebars-build
# with a stand-in pacman, made-up Hyprland headers and a stand-in compile.
# It builds once for what is installed and records the ABI string; it builds
# again only when a watched package changes; a failed build keeps the
# previous plugin only while its ABI string still matches, and always exits
# 0; a Hyprland outside the supported series isn't built for; --remove
# removes it all. Then karchy-hyprland-titlebars-notice says what the build
# recorded. Needs g++ (hyprland-abi.sh) and jq.
# Usage: tests/titlebars-build.sh [repo root]
set -uo pipefail
root=$(realpath "${1:-.}")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
pass=0 failures=0
check() { if [[ $2 == "$3" ]]; then pass=$((pass + 1)); else failures=$((failures + 1)); echo "FAIL: $1: got [$2] want [$3]"; fi; }

pkg=$root/packaging/pkgbuilds/karchy-hyprland-titlebars
mkdir -p "$tmp/bin" "$tmp/share/src" "$tmp/lib"
cp "$pkg/hyprland-abi.sh" "$tmp/lib/"
echo "0.57 0.58" >"$tmp/share/hyprland-range"
echo "source" >"$tmp/share/src/main.cpp"

# pacman -Q: the installed packages in $tmp/installed ("name version").
cat >"$tmp/bin/pacman" <<'EOF'
#!/bin/bash
[[ $1 == -Q ]] || exit 1
shift
found=1
for name in "$@"; do
  line=$(grep "^$name " "$TEST_INSTALLED") && { echo "$line"; found=0; }
done
exit $found
EOF
# The journal stays out of it.
printf '#!/bin/sh\nexit 0\n' >"$tmp/bin/logger"
# pacman's vercmp where it is missing (a CI runner): versions without pkgrel.
if ! command -v vercmp >/dev/null; then
  cat >"$tmp/bin/vercmp" <<'EOF'
#!/bin/bash
[[ $1 == "$2" ]] && { echo 0; exit; }
[[ $(printf '%s\n%s\n' "$1" "$2" | sort -V | head -n 1) == "$1" ]] && echo -1 || echo 1
EOF
fi
chmod +x "$tmp/bin"/*
export PATH=$tmp/bin:$PATH TEST_INSTALLED=$tmp/installed

# Hyprland's headers as a release has them; $1 is hyprutils' version.
headers() {
  mkdir -p "$tmp/headers/src/plugins"
  cat >"$tmp/headers/src/version.h" <<EOF
#pragma once
#define GIT_COMMIT_HASH    "11cbc6c577b84ffb1edf4df3fc5b6128c3ae6947"
#define AQUAMARINE_VERSION "0.16.0"
#define HYPRUTILS_VERSION  "$1"
EOF
  cat >"$tmp/headers/src/plugins/PluginAPI.hpp" <<'EOF'
APICALL EXPORT const char* __hyprland_api_get_client_hash() {
    static auto stripPatch = [](const char* ver) -> std::string {
        std::string_view v = ver;
        if (!v.contains('.'))
            return std::string{v};
        return std::string{v.substr(0, v.find_last_of('.'))};
    };
    static const std::string ver = std::format("{}_aq_{}_hu_{}", GIT_COMMIT_HASH, stripPatch(AQUAMARINE_VERSION), stripPatch(HYPRUTILS_VERSION));
    return ver.c_str();
}
EOF
}
installed() { printf '%s\n' "hyprland $1" "hyprutils 0.14.4-1" "karchy-hyprland-titlebars ${2:-0.7.2.karchy1-1}" >"$tmp/installed"; }

dest=$tmp/dest
export KARCHY_TITLEBARS_SHARE=$tmp/share KARCHY_TITLEBARS_LIB=$tmp/lib KARCHY_TITLEBARS_DEST=$dest \
  KARCHY_TITLEBARS_HEADERS=$tmp/headers
# shellcheck disable=SC2016  # run by the build, in bash
ok_compile='mkdir -p build && echo "plugin $RANDOM" >build/titlebars.so'
bad_compile='echo "barDeco.cpp:12: error: no member named foo"; false'
build() { KARCHY_TITLEBARS_COMPILE=${COMPILE:-$ok_compile} bash "$pkg/titlebars-build" "$@" 2>&1; }
state() { sed -n 's/^state=//p' "$dest/status"; }

headers 0.14.4
installed 0.57.2-2

# 1. The first build: the plugin, its ABI string, what it was built from.
out=$(build); status=$?
check "builds" "$(tail -n 1 <<<"$out" | cut -d' ' -f1-6)" "Window titlebars: built for Hyprland 0.57.2"
check "exit" "$status" "0"
check "plugin" "$([[ -s $dest/titlebars.so ]] && echo yes)" "yes"
check "abi recorded" "$(cat "$dest/hyprland-abi")" "11cbc6c577b84ffb1edf4df3fc5b6128c3ae6947_aq_0.16_hu_0.14"
check "state ok" "$(state)" "ok"
check "status names the version" "$(sed -n 's/^hyprland=//p' "$dest/status")" "0.57.2"
first=$(cat "$dest/titlebars.so")

# 2. Nothing changed: no build.
check "nothing changed" "$(build)" "Window titlebars: already built for Hyprland 0.57.2"
check "same plugin" "$(cat "$dest/titlebars.so")" "$first"

# 3. A new plugin package: built again.
installed 0.57.2-2 0.7.2.karchy2-1
build >/dev/null
check "rebuilt for a new package" "$([[ $(cat "$dest/titlebars.so") != "$first" ]] && echo yes)" "yes"
check "--force builds anyway" "$(build --force | tail -n 1 | cut -d' ' -f3-4)" "built for"

# 4. A Hyprland rebuild that fails to compile, same ABI string: the plugin
# stays, the transaction isn't failed, the log says why.
installed 0.57.2-3 0.7.2.karchy2-1
kept=$(cat "$dest/titlebars.so")
out=$(COMPILE=$bad_compile build); status=$?
check "failure exits 0" "$status" "0"
check "failure says so" "$(tail -n 1 <<<"$out" | cut -d';' -f1)" "Window titlebars: couldn't be built for Hyprland 0.57.2"
check "state failed" "$(state)" "failed"
check "same ABI: plugin kept" "$(cat "$dest/titlebars.so")" "$kept"
check "same ABI: string kept" "$([[ -s $dest/hyprland-abi ]] && echo yes)" "yes"
check "log has the error" "$(grep -c 'no member named foo' "$dest/build.log")" "1"
# ... and the next run tries again.
check "a failure is tried again" "$(build | tail -n 1 | cut -d' ' -f3-4)" "built for"

# 5. Fails against a Hyprland with another ABI string: the old plugin goes.
headers 0.15.0
installed 0.57.2-4 0.7.2.karchy2-1
COMPILE=$bad_compile build >/dev/null
check "new ABI: plugin removed" "$([[ -e $dest/titlebars.so || -e $dest/hyprland-abi ]] && echo there || echo gone)" "gone"
check "new ABI: state failed" "$(state)" "failed"
build >/dev/null
check "new ABI: built" "$(cat "$dest/hyprland-abi")" "11cbc6c577b84ffb1edf4df3fc5b6128c3ae6947_aq_0.16_hu_0.15"

# 6. A Hyprland newer than the supported series: not built for, nothing left.
installed 0.58.0-1
out=$(build)
check "unsupported says so" "$out" "Window titlebars: Hyprland 0.58.0 is outside the versions they support (0.57); they stay off"
check "unsupported state" "$(state)" "unsupported"
check "unsupported: nothing to load" "$([[ -e $dest/hyprland-abi ]] && echo there || echo gone)" "gone"
check "supported series" "$(sed -n 's/^supported=//p' "$dest/status")" "0.57"
# ... a package that supports it builds.
echo "0.57 0.59" >"$tmp/share/hyprland-range"
build >/dev/null
check "widened: built for 0.58" "$(state)" "ok"
installed 0.59.1-1
build >/dev/null
check "widened: series named" "$(sed -n 's/^supported=//p' "$dest/status")" "0.57 to 0.58"
echo "0.57 0.58" >"$tmp/share/hyprland-range"

# 7. No Hyprland: nothing.
: >"$tmp/installed"
check "no Hyprland" "$(build)" "Window titlebars: Hyprland isn't installed; nothing to build"

# 8. --remove.
build --remove
check "removed" "$([[ -e $dest ]] && echo there || echo gone)" "gone"

# The notice: what the build recorded, once per Hyprland build.
for cmd in gdbus hyprctl; do printf '#!/bin/sh\nexit 0\n' >"$tmp/bin/$cmd"; done
# shellcheck disable=SC2016  # the stand-in's own text
printf '#!/bin/bash\nprintf "%%s|" "$@" >>"$TEST_SENT"; echo >>"$TEST_SENT"\n' >"$tmp/bin/karchy-notification-send"
ln -sf "$root/bin/karchy-i18n" "$tmp/bin/karchy-i18n"
chmod +x "$tmp/bin"/*
export TEST_SENT=$tmp/sent KARCHY_PATH=$root XDG_STATE_HOME=$tmp/state XDG_CONFIG_HOME=$tmp/config
notice() {
  : >"$TEST_SENT"
  mkdir -p "$dest"
  printf 'state=%s\nhyprland=0.57.3\nsupported=0.57\n' "$1" >"$dest/status"
  bash "$root/bin/karchy-hyprland-titlebars-notice" "abi-$2"
  cut -d'|' -f5- "$TEST_SENT" | head -n 1
}
check "notice: failed" "$(notice failed 1)" "Window titlebars are off|They couldn't be built for Hyprland 0.57.3. The build's log is /var/lib/karchy-hyprland-titlebars/build.log.|"
check "notice: once per build" "$(notice failed 1)" ""
check "notice: building" "$(notice building 2)" "Window titlebars are off|They're being built for this version of Hyprland, and appear the next time you sign in.|"
check "notice: unsupported" "$(notice unsupported 3)" "Window titlebars are off|They work with Hyprland 0.57, and Hyprland 0.57.3 is installed.|"
check "notice: built for another" "$(notice ok 4)" "Window titlebars are off|They were built for another build of Hyprland. Reinstalling karchy-hyprland-titlebars builds them for this one.|"

# karchy.patch's drag snap (D-312): the options workspace-modes.lua sets are
# the ones the patch registers, the handler it names is snap.lua's, and the
# new source is in the build.
patch=$pkg/karchy.patch
modes=$root/default/hypr/workspace-modes.lua
for option in $(grep -o '^ *snap_[a-z_]*\(handler\|color\|size\) =' "$modes" | tr -d ' =' | sort -u); do
  check "patch registers $option" "$(grep -c "^+.*\"plugin:hyprbars:$option\"" "$patch")" "1"
done
handler=$(sed -n 's/^ *snap_handler = "\(.*\)",$/\1/p' "$modes")
check "handler is o.drag_snap" "$handler" "o.drag_snap"
check "snap.lua defines it" "$(grep -c "^function ${handler//./\\.}(" "$root/default/hypr/snap.lua")" "1"
check "karchySnap.cpp is built" "$(grep -c '^+set(SRC .*karchySnap\.cpp' "$patch")" "1"
check "performSnap's signature is checked" "$(grep -c '^+.*static_assert.*performSnap' "$patch")" "1"

echo "titlebars-build: $pass passed, $failures failed"
((failures == 0))
