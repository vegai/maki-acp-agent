#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
maki_bin="${MAKI_BIN:-maki}"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

mkdir -p "$tmp/maki/lua"
ln -s "$root/lua/maki_acp" "$tmp/maki/lua/maki_acp"
ln -s "$root/tests/spec.lua" "$tmp/maki/lua/spec.lua"
ln -s "$root/tests/helpers.lua" "$tmp/maki/lua/helpers.lua"
ln -s "$root/plugin.toml" "$tmp/maki/plugin.toml"

printf 'require("spec")\n' >"$tmp/maki/init.lua"

if ! XDG_CONFIG_HOME="$tmp" XDG_DATA_HOME="$tmp/data" XDG_STATE_HOME="$tmp/state" XDG_CACHE_HOME="$tmp/cache" \
  "$maki_bin" prompt system >"$tmp/out" 2>"$tmp/err"; then
  cat "$tmp/err" >&2
  cat "$tmp/out" >&2
  exit 1
fi

if ! grep -q 'ACP_SPEC_DONE' "$tmp/out"; then
  echo "spec did not reach the completion sentinel" >&2
  cat "$tmp/err" >&2
  cat "$tmp/out" >&2
  exit 1
fi

if ! XDG_CONFIG_HOME="$tmp" XDG_DATA_HOME="$tmp/data" XDG_STATE_HOME="$tmp/state" XDG_CACHE_HOME="$tmp/cache" \
  "$maki_bin" prompt --tools --names >"$tmp/tools" 2>"$tmp/tools.err"; then
  cat "$tmp/tools.err" >&2
  exit 1
fi

if ! grep -qx 'acp' "$tmp/tools"; then
  echo "the acp tool did not register" >&2
  cat "$tmp/tools.err" >&2
  cat "$tmp/tools" >&2
  exit 1
fi
