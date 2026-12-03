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

if [ "${MAKI_ACP_JOB_TESTS:-0}" = "1" ] && ! "$root/tests/has_chansend.sh" "$maki_bin"; then
  echo "job spec skipped: this maki has no job stdin API (maki.fn.chansend)" >&2
elif [ "${MAKI_ACP_JOB_TESTS:-0}" = "1" ]; then
  sed "s|@FAKE_AGENT@|$root/tests/fake_acp_agent.py|" "$root/tests/job_spec.lua" >"$tmp/maki/lua/job_spec.lua"
  printf 'require("spec")\nrequire("job_spec")\n' >"$tmp/maki/init.lua"
  if ! XDG_CONFIG_HOME="$tmp" XDG_DATA_HOME="$tmp/data" XDG_STATE_HOME="$tmp/state" XDG_CACHE_HOME="$tmp/cache" \
    "$maki_bin" prompt system >"$tmp/job_out" 2>"$tmp/job_err"; then
    cat "$tmp/job_err" >&2
    cat "$tmp/job_out" >&2
    exit 1
  fi
  if ! grep -q 'ACP_JOB_SPEC_DONE' "$tmp/job_out"; then
    echo "job spec did not reach the completion sentinel" >&2
    cat "$tmp/job_err" >&2
    cat "$tmp/job_out" >&2
    exit 1
  fi
fi

if [ "${MAKI_ACP_LIVE:-0}" = "1" ]; then
  ln -s "$root/tests/live_spec.lua" "$tmp/maki/lua/live_spec.lua"
  printf 'require("spec")\nrequire("live_spec")\n' >"$tmp/maki/init.lua"
  if ! XDG_CONFIG_HOME="$tmp" XDG_DATA_HOME="$tmp/data" XDG_STATE_HOME="$tmp/state" XDG_CACHE_HOME="$tmp/cache" \
    "$maki_bin" prompt system >"$tmp/live_out" 2>"$tmp/live_err"; then
    cat "$tmp/live_err" >&2
    cat "$tmp/live_out" >&2
    exit 1
  fi
  if ! grep -q 'ACP_LIVE_SPEC_DONE' "$tmp/live_out"; then
    echo "live spec did not reach the completion sentinel" >&2
    cat "$tmp/live_err" >&2
    cat "$tmp/live_out" >&2
    exit 1
  fi
fi

if ! grep -q 'ACP_SPEC_DONE' "$tmp/out"; then
  echo "spec did not reach the completion sentinel" >&2
  cat "$tmp/err" >&2
  cat "$tmp/out" >&2
  exit 1
fi

mkdir -p "$tmp/smoke/maki/lua"
ln -s "$root/lua/maki_acp" "$tmp/smoke/maki/lua/maki_acp"
ln -s "$root/plugin/acp.lua" "$tmp/smoke/maki/lua/acp_entry.lua"
ln -s "$root/plugin.toml" "$tmp/smoke/maki/plugin.toml"
printf 'require("acp_entry")\n' >"$tmp/smoke/maki/init.lua"

if ! XDG_CONFIG_HOME="$tmp/smoke" XDG_DATA_HOME="$tmp/smoke/data" XDG_STATE_HOME="$tmp/smoke/state" XDG_CACHE_HOME="$tmp/smoke/cache" \
  "$maki_bin" prompt --tools >"$tmp/tools.json" 2>"$tmp/tools.err"; then
  cat "$tmp/tools.err" >&2
  exit 1
fi

if ! python3 - "$tmp/tools.json" <<'PY'
import json
import sys

text = open(sys.argv[1], encoding="utf-8").read()
start = text.find("[")
if start < 0:
    raise SystemExit("no tool definitions in output")
tools = json.loads(text[start:])
tool = next((t for t in tools if t.get("name") == "acp"), None)
if tool is None:
    raise SystemExit("the acp tool did not register")
if not tool.get("description", "").startswith("Hand a task"):
    raise SystemExit("wrong acp description")
schema = tool.get("input_schema") or tool.get("parameters") or {}
profile = schema.get("properties", {}).get("profile", {})
if profile.get("enum") != ["read", "code"]:
    raise SystemExit("wrong profile enum")
if schema.get("required") != ["task"]:
    raise SystemExit("wrong required fields")
PY
then
  echo "tool definition smoke test failed" >&2
  cat "$tmp/tools.err" >&2
  cat "$tmp/tools.json" >&2
  exit 1
fi
