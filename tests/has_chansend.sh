#!/usr/bin/env bash
set -euo pipefail

bin="${1:-maki}"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

mkdir -p "$tmp/maki"
printf 'if maki.fn.chansend then print("HAS_CHANSEND") end\n' >"$tmp/maki/init.lua"

XDG_CONFIG_HOME="$tmp" XDG_DATA_HOME="$tmp/data" XDG_STATE_HOME="$tmp/state" XDG_CACHE_HOME="$tmp/cache" \
  "$bin" prompt system 2>/dev/null | grep -q HAS_CHANSEND
