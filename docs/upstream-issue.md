# Lua job API: stdin pipes for ACP clients

Posted as https://github.com/tontinton/maki/issues/1912.

## Proposal

Add the Neovim job API pieces a Lua ACP client needs:

- `jobstart(cmd, { stdin = "pipe" | "null" })`, default `"null"` as today.
- `maki.fn.chansend(id, data)`:
  - `data` is a string or a list of lines.
  - List items are joined with newline separators; a newline inside an item
    becomes NUL; the last item has no trailing newline.
  - Returns `(bytes, nil)` or `(nil, err)`.
  - Waits for capacity; the queue is bounded.
- `maki.fn.chanclose(id, "stdin")`:
  - Closes stdin so the child reads EOF.
  - Returns `(1, nil)` or `(nil, err)`, as Neovim does.
  - `"stdin"` is the default stream; other streams are rejected.

`jobstart` keeps its current `scope`, process-group kill, provider-key
stripping and lifecycle behavior. The additions are purely additive.

## Use case

`maki-acp-agent` (working repo: <https://github.com/vegai/maki-acp-agent>)
runs an ACP agent such as Mistral Vibe (`vibe-acp`) as a delegated worker. ACP
is newline-delimited JSON-RPC over the child's stdin/stdout. Without a writable
stdin the Lua plugin can start the agent but cannot send `initialize`,
`session/new` or `session/prompt`.

The plugin is opt-in and third-party. It is not a vendor provider and does not
belong in the bundled plugins.

## Why these names and semantics

They match Neovim's `jobstart` / `chansend` / `chanclose` names and semantics,
with the error-return differences documented below, so a plugin written for
Neovim needs few changes. `stdin = "null"` stays the default because a job
that reads an open pipe with no data hangs; Neovim's `"pipe"` default is the
opposite trade-off.

## Implementation

A branch is prepared and tested as `feat/lua-job-stdin`:

- `JobStore::stdin_writer` / `take_stdin`, a bounded byte queue and a writer
  task; no Lua in `Drop`.
- `jobstart` `stdin` option and the two functions, with `Run` permission
  gating.
- Tests for pipe/null, EOF, ownership, backpressure, close while a send is
  parked, a grandchild holding the pipe, and process exit with unread stdin.
- Generated Lua API docs and `maki.d.luau`.

## Policy note

Mistral support has stated that ACP sessions served by `vibe-acp` stay on the
Vibe allowance after 2026-12-01, and that using Vibe through ACP inside another
editor is allowed. This is a support statement, not a published rule; the
plugin documents the wording and caveats. The job API itself is
provider-agnostic.

## AI disclosure

The implementation and this issue were prepared with AI assistance, as
`CONTRIBUTING.md` asks. A human will review and send it.
