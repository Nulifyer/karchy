#!/bin/bash
# The plugin ABI string (D-217): the titlebars package's build-time helper
# (packaging/pkgbuilds/karchy-hyprland-titlebars/hyprland-abi.sh, which
# compiles Hyprland's own __hyprland_api_get_client_hash) and the session's
# reader (default/hypr/plugin-abi.lua) give the same string, for Hyprland
# 0.57's format and for 0.58's, which drops "_hlg_" (hyprwm/Hyprland#16889).
# Also the installed Hyprland's headers, when there are any.
# Needs g++ and lua.
# Usage: tests/plugin-abi.sh [repo root]
set -uo pipefail
root=$(realpath "${1:-.}")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
pass=0 failures=0
check() { if [[ $2 == "$3" ]]; then pass=$((pass + 1)); else failures=$((failures + 1)); echo "FAIL: $1: got [$2] want [$3]"; fi; }

compiled() { bash "$root/packaging/pkgbuilds/karchy-hyprland-titlebars/hyprland-abi.sh" "$1" 2>&1; }
read_by_lua() {
  KARCHY_PATH=$root HEADERS=$1 lua -e 'package.path = os.getenv("KARCHY_PATH") .. "/?.lua;" .. package.path
    print(require("default.hypr.plugin-abi").installed(os.getenv("HEADERS")) or "nil")'
}

# One header tree: version.h, and PluginAPI.hpp with the function as that
# release has it.
headers() {
  local dir=$1 format=$2 args=$3
  mkdir -p "$dir/src/plugins"
  cat >"$dir/src/version.h" <<'EOF'
#pragma once
#define GIT_COMMIT_HASH    "11cbc6c577b84ffb1edf4df3fc5b6128c3ae6947"
#define GIT_TAG            "v0.57.2"

#define AQUAMARINE_VERSION "0.16.0"
// clang-format off
#define AQUAMARINE_VERSION_MAJOR 0
// clang-format on
#define HYPRLANG_VERSION     "0.6.8"
#define HYPRUTILS_VERSION    "0.14.4"
#define HYPRCURSOR_VERSION   "0.1.14"
#define HYPRGRAPHICS_VERSION "0.7.0"
EOF
  cat >"$dir/src/plugins/PluginAPI.hpp" <<EOF
APICALL EXPORT const char*        __hyprland_api_get_hash();
APICALL inline EXPORT const char* __hyprland_api_get_client_hash() {
    static auto stripPatch = [](const char* ver) -> std::string {
        std::string_view v = ver;
        if (!v.contains('.'))
            return std::string{v};

        return std::string{v.substr(0, v.find_last_of('.'))};
    };

    static const std::string ver = std::format("$format", GIT_COMMIT_HASH, $args);

    return ver.c_str();
}
// NOLINTEND
EOF
}

headers "$tmp/0.57" "{}_aq_{}_hu_{}_hg_{}_hc_{}_hlg_{}" \
  'stripPatch(AQUAMARINE_VERSION), stripPatch(HYPRUTILS_VERSION),
                                               stripPatch(HYPRGRAPHICS_VERSION), stripPatch(HYPRCURSOR_VERSION), stripPatch(HYPRLANG_VERSION)'
want057=11cbc6c577b84ffb1edf4df3fc5b6128c3ae6947_aq_0.16_hu_0.14_hg_0.7_hc_0.1_hlg_0.6
check "0.57 compiled" "$(compiled "$tmp/0.57")" "$want057"
check "0.57 read" "$(read_by_lua "$tmp/0.57")" "$want057"

headers "$tmp/0.58" "{}_aq_{}_hu_{}_hg_{}_hc_{}" \
  'stripPatch(AQUAMARINE_VERSION), stripPatch(HYPRUTILS_VERSION),
                                               stripPatch(HYPRGRAPHICS_VERSION), stripPatch(HYPRCURSOR_VERSION)'
want058=11cbc6c577b84ffb1edf4df3fc5b6128c3ae6947_aq_0.16_hu_0.14_hg_0.7_hc_0.1
check "0.58 compiled" "$(compiled "$tmp/0.58")" "$want058"
check "0.58 read" "$(read_by_lua "$tmp/0.58")" "$want058"

# A version without a patch number keeps it whole, as stripPatch does.
sed -i 's/"0.1.14"/"7"/' "$tmp/0.58/src/version.h"
check "no dot" "$(read_by_lua "$tmp/0.58")" "${want058%_hc_*}_hc_7"
check "no dot compiled" "$(compiled "$tmp/0.58")" "${want058%_hc_*}_hc_7"

# Something the reader doesn't understand gives nothing (titlebars stay off).
sed -i 's/stripPatch(HYPRUTILS_VERSION)/HYPRUTILS_VERSION + 1/' "$tmp/0.58/src/plugins/PluginAPI.hpp"
check "unknown argument" "$(read_by_lua "$tmp/0.58")" "nil"
check "no headers" "$(read_by_lua "$tmp/none")" "nil"
check "no headers compiled" "$(compiled "$tmp/none" >/dev/null 2>&1; echo $?)" "1"

if [[ -f /usr/include/hyprland/src/plugins/PluginAPI.hpp ]]; then
  check "installed Hyprland" "$(read_by_lua /usr/include/hyprland)" "$(compiled /usr/include/hyprland)"
fi

echo "plugin-abi: $pass passed, $failures failed"
((failures == 0))
