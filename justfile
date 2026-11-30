default:
    @just --list

test: test-unit test-job

test-unit:
    MAKI_BIN="${MAKI_BIN:-maki}" tests/run.sh

test-job:
    MAKI_ACP_JOB_TESTS=1 MAKI_BIN="${MAKI_BIN:-$HOME/git/maki/target/debug/maki}" tests/run.sh

test-fixtures: test-job

test-live:
    MAKI_ACP_LIVE=1 MAKI_BIN="${MAKI_BIN:-$HOME/git/maki/target/debug/maki}" tests/run.sh

fmt:
    stylua lua tests plugin

lint:
    @if ! command -v luau-analyze >/dev/null; then echo "luau-analyze not installed"; exit 0; fi; \
    ! luau-analyze --formatter=plain lua tests | grep -vE ': \([EW][0-9]+\) TypeError:'
