# maki-acp-agent

Hand a task to an ACP agent, starting with Mistral Vibe, from maki. The agent
runs its own loop and tools; maki decides whether the task starts, which
profile it uses, and how each of the agent's approval requests is answered.

This repository is a third-party plugin. The maki side needs the job stdin
API (`jobstart{ stdin = "pipe" }`, `chansend`, `chanclose`), which is not in a
released maki yet.

## Requirements

- maki with the job stdin API. Until the first release containing it, build
  the `feat/lua-job-stdin` branch and use `target/debug/maki`.
- Mistral Vibe 3.1.5 or newer, with `vibe-acp` on `PATH` and a saved login:
  `vibe --setup` or the interactive `vibe`.
- `python3` only for the test fake agent; the plugin itself is pure Lua.

## Install

```lua
maki.pack.add({
  { src = "https://github.com/vegai/maki-acp-agent", version = "main" },
})
```

## Configure

On install, approve `run`, `fs_read` and `fs_write`: the agent needs a job
with a stdin pipe, the working directory and the state directory, and the code
profile needs the worktree paths. The
approval is interactive, so a headless `maki -p` run that installs here cannot
grant it; the test harness loads the plugin from a local directory instead
(`tests/run.sh`). One agent per install for v1:

```lua
maki.setup({
  plugins = {
    acp = {
      agent = "vibe",
      command = "vibe-acp",
      profile = "read",
      allow_shell = false,
      keep_worktree = false,
    },
  },
})
```

`command` is a shell string, so a wrapper script can add arguments.

An agent that answers `auth_required` gets the login methods it advertises in
the error, so a missing sign-in reads as one instead of a protocol failure.

## Use

The tool is `acp`:

```lua
-- The model calls it with a task, optionally overriding the profile.
acp({ task = "Find where retries are implemented", profile = "read" })
```

Permission scopes are `acp:<agent>:<profile>`. Allow the read profile alone
with an exact rule:

```toml
[[permissions.allow]]
tool = "acp"
scope = "acp:vibe:read"
```

`acp:vibe:*` also covers `code`, because permission scopes prefix-match a
trailing `*`. Do not use it unless shell and edits are intended.

## Profiles

### `read` (default)

- Enables only `read_file`, `grep` and `todo` through `VIBE_ENABLED_TOOLS`
  when `agent = "vibe"`. Vibe denies writes and shell commands that are not in
  the allowlist.
- Forces approval mode `ask` and rejects every permission request. With an
  agent other than `agent = "vibe"` the allowlist does not exist, so the run
  happens in an isolated worktree too, and anything it writes is discarded.
- Works in the live checkout.
- Best effort: Vibe's reads ignore maki's denied paths, so a secret readable
  by Vibe stays readable.

### `code`

- Creates a throwaway detached git worktree under maki's state dir, based on
  `git stash create` (uncommitted tracked edits) or `HEAD`.
- Forces `ask`. Edits inside the worktree are allowed once each; paths outside
  it are rejected. Shell commands are rejected unless `allow_shell = true`.
- Returns a `git diff` that includes new files. Apply it with `git apply`
  through maki's `bash`; the plugin does not apply it.
- Needs at least one commit in the project.
- Removes the worktree afterwards, or keeps it on failure or with
  `keep_worktree = true`. A cancelled run stops the agent and removes it the
  same way.
- Gaps: untracked input files, submodules, symlinks, and path normalization
  are not fully covered. Treat the worktree as best-effort isolation.

## Usage and billing

The plugin does not read `/billing/budget`. The Mistral provider already owns
`/usage` and the account budget; each ACP turn reports Vibe's own
`session/prompt` token usage in the tool output. Keeping billing in the
provider avoids a second credential path, a duplicate HTTP call per task, and
a stale per-task reading.

## Security

- maki's tools, permission rules and denied paths do not apply inside the
  agent's task. Vibe's own tools, sandbox and approval policy decide what
  happens there.
- The plugin advertises no `fs`, `terminal` or elicitation capabilities, so
  Vibe runs its tools locally.
- Vibe reads `AGENTS.md` even when the folder is untrusted. Repository
  instructions can influence a worker. The tool allowlist and approval policy
  are the hard boundary.
- Vibe's own config (default mode, permanent grants, MCP servers, hooks)
  applies to worker sessions. The plugin overrides mode and tools; it cannot
  isolate the rest without a separate `VIBE_HOME`, which would lose the login.
- The plugin never selects `allow_always` or a permanent approval option.
- Provider keys are stripped by maki's job environment. Vibe authenticates
  with its own saved login. A missing key becomes a `vibe --setup` hint.

## Policy

Mistral support has stated that ACP sessions served by `vibe-acp` stay on the
Vibe allowance. The wording, source, caveats and unverified Reddit post are in
[`docs/policy-evidence.md`](docs/policy-evidence.md). Do not claim more than
that document records.

## Versions and tests

Tested with Vibe 3.1.5 and the maki job API branch at `eea3332c`.

```sh
just test-unit    # pure Lua, installed maki
just test-job     # real job transport + fake ACP agent, built maki
just test-live    # opt-in, real vibe-acp; spends Vibe usage
```

`just test-job` expects `~/git/maki/target/debug/maki`; override with
`MAKI_BIN`. `just test-live` also needs a logged-in Vibe.

Local check gaps: `stylua 2.6.0` rejects the Luau syntax option used by maki's
own `.stylua.toml`, and `luau-analyze` is not installed here, so `just fmt`
and `just lint` cannot be used as gates in this environment. Run them in maki's
pinned dev shell. Pure-Lua tests also run on the installed maki; the job and
live tests require the built branch.

The spike evidence is in [`docs/spike-findings.md`](docs/spike-findings.md);
the sanitized wire transcripts are under `spike/transcripts/`.

## License

MIT.
