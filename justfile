default:
    @just --list

test-unit:
    MAKI_BIN="${MAKI_BIN:-maki}" tests/run.sh

test-job:
    MAKI_BIN="${MAKI_BIN:-$HOME/git/maki/target/debug/maki}" tests/run.sh

fmt:
    stylua lua tests plugin

lint:
    luau-analyze --formatter=plain lua tests || true
