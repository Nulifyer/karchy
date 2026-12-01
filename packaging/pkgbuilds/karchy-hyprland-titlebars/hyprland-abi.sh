#!/bin/bash
# Print the "Version ABI string" a plugin built against the Hyprland headers
# under ROOT (default /usr/include/hyprland) is checked against (D-217): what
# __hyprland_api_get_client_hash() returns. Its body is taken from that
# Hyprland's own PluginAPI.hpp and compiled with its version.h, so the result
# follows whatever format that Hyprland uses (0.58 drops "_hlg_",
# hyprwm/Hyprland#16889). default/hypr/plugin-abi.lua reads the same function
# at session start; tests/plugin-abi.sh checks the two agree.
#
# Usage: hyprland-abi.sh [ROOT]
set -euo pipefail

root=${1:-/usr/include/hyprland}
api=$root/src/plugins/PluginAPI.hpp
[[ -f $api && -f $root/src/version.h ]] || { echo "hyprland-abi: no Hyprland headers in $root" >&2; exit 1; }

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
body=$(sed -n '/__hyprland_api_get_client_hash() {/,/^}/p' "$api" |
  sed '1s/.*__hyprland_api_get_client_hash() {/static const char* clientHash() {/')
[[ $body == "static const char* clientHash() {"* ]] || { echo "hyprland-abi: $api has no __hyprland_api_get_client_hash() body" >&2; exit 1; }
cat >"$work/abi.cpp" <<EOF
#include <cstdio>
#include <format>
#include <string>
#include <string_view>
#include "$root/src/version.h"
$body
int main() { std::puts(clientHash()); }
EOF
"${CXX:-g++}" -std=c++23 -o "$work/abi" "$work/abi.cpp"
"$work/abi"
