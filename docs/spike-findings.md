# ACP spike findings

Date: 2026-11-29. Vibe 3.1.5 (`vibe-acp` 3.1.5), authenticated with a stored
login (fresh `VIBE_HOME` fails; see Auth). Probe:
`spike/acp_probe.py`. Sanitized transcripts in `spike/transcripts/`.

Each claim is marked CONFIRMED (observed on the wire), CHANGED (the source
plan's wording is no longer accurate), or UNVERIFIED.

## Scenarios

| Transcript | What it exercised |
|---|---|
| `wire.ndjson` | initialize with fs/terminal/elicitation, read+write+shell, allow once |
| `tools.ndjson` | `VIBE_ENABLED_TOOLS` as a comma list (negative test) |
| `tools-json.ndjson` | read-only allowlist, write/shell denied |
| `tools-code.ndjson` | code allowlist, write+shell allowed once |
| `agents-md.ndjson` | untrusted folder, `AGENTS.md` read |
| `reject.ndjson` | every permission request rejected |
| `cancel.ndjson` | `session/cancel` during a turn |
| `edit-tool.ndjson` | `edit` tool on an existing file |
| `grep-todo.ndjson` | `todo` tool; grep used bash instead |
| `auto-default.ndjson` | user default `auto-approve`, then `set_mode("ask")` |
| `auth-missing-key.ndjson` | fresh `VIBE_HOME`, no keyring login |

`Transcript.close` rewrites the file with the session-id redaction after the
id is known, so re-running the probe reproduces the sanitized form.

## 3.1 Vibe runs every tool locally

**CONFIRMED.** With `fs.readTextFile`, `fs.writeTextFile`, `terminal` and form
elicitation advertised in `initialize`, no `fs/*`, `terminal/*` or
elicitation request reached the client. Every observed tool call ran locally:
`read_file`, `write_file`, `bash`. Titles and `rawInput` arrive in
`session/update` while the tool runs.

No client-side file or terminal handlers are needed for v1. No ACP
`initialized` notification was sent; `session/new` directly followed
`initialize`, and Vibe 3.1.5 accepted it. The plugin can do the same.

## 3.2 What the client controls

### Approvals

**CONFIRMED.** Every approval arrives as `session/request_permission` with only
`sessionId` and `toolCall.toolCallId`; the plugin must match it to the earlier
`tool_call` update. In `wire.ndjson` the id of the write permission matched the
preceding `Writing probe-done.txt` `tool_call` id.

Options in ask mode, for a file write and a shell command:

```
allow_once, allow_always, allow_always_permanent, reject_once
```

The shell options carried `_meta.required_permissions` with a command pattern
(`printf probe-shell-ok`, session pattern `printf *`). The plugin must select
`allow_once` or `reject_once`; never `allow_always*`.

Rejecting a write made that tool call `failed` with
`Tool execution denied by approval callback`; the turn still ended normally
(`stopReason: end_turn`). The model then ran `ls` to verify, which completed
without a permission request: ask mode does not prompt for every command. A
read-only profile therefore cannot rely on "reject everything"; it needs the
tool allowlist below as well.

### Modes

**CONFIRMED.** `session/new` reported `currentModeId: accept-edits` and
available modes `ask`, `accept-edits`, `smart-approve`, `auto-approve`.
`session/set_mode {modeId: "ask"}` returned `{}` and sent no
`current_mode_update`; the next write and shell calls did prompt, so ask held.

**CONFIRMED** against both a user default of `accept-edits` and a user default
of `auto-approve` (a temporary `VIBE_HOME` with `default_approval_policy =
"auto-approve"`; `session/new` then reported `currentModeId: auto-approve`,
and the write still produced a permission request after `set_mode("ask")`).

**UNVERIFIED:** any way to read the current mode after `set_mode`; there is no
mode-read method in the observed protocol, so the plugin should treat the
empty `set_mode` result as accepted and then behave defensively.

### Tool set

**CHANGED.** `VIBE_ENABLED_TOOLS` works, but only as a JSON array, because the
field is a pydantic `list[str]`:

```
VIBE_ENABLED_TOOLS='["read_file","grep","todo"]'
```

A comma list (`read_file,grep,todo`) is silently ignored; the write and shell
calls still ran. Use JSON. The variable must be set in the spawned process
environment; `vibe-acp` has no flags for it.

With the read-only allowlist, `read_file` worked; `write_file` and `bash` were
denied by the approval policy without a permission request. With the code
allowlist `["read_file","grep","todo","write_file","edit","bash"]`, read,
write and shell all worked after `allow_once`.

Exact builtin names observed as a tool call: `read_file`, `write_file`,
`edit`, `bash`, `todo`. `grep` is a builtin class in Vibe's source and is
accepted in the allowlist, but no run produced a grep tool call: the model
used `read_file` or `bash` instead. An unknown name in the allowlist is also
accepted silently, so acceptance is not proof; verify `grep` on the wire in
P2.7 before relying on it. Other builtins exist (`task`, `skill`,
`web_fetch`, `web_search`, `ask_user_question`, git shell variants); v1 does
not enable them.

`ask_user_question` is added to `NON_INTERACTIVE_DISABLED_TOOLS` when the
client does not advertise form elicitation. The plugin advertises none, so it
stays off. **CONFIRMED by source and by the absence of user-input requests.**

### Working directory

**CONFIRMED.** `session/new.cwd` was honored; all tool paths stayed under the
temp directory.

### MCP

**UNVERIFIED.** No MCP servers were configured. The plan's claim that stdio
and HTTP are accepted and SSE/ACP are rejected was not tested.

### Cancel

**CONFIRMED.** `session/cancel` during a turn produced
`stopReason: cancelled`, `usage` all zero, in about one second. The plugin
must still stop the job after the response.

## 3.3 Auth, trust, identity

### Auth

**CONFIRMED.** A stored login needs no `authenticate` call. With a fresh
`VIBE_HOME` and no keyring entry, `initialize` still succeeds, but
`session/new` fails with JSON-RPC error
`-32000: Missing API key for mistral provider.` The plugin should map this to
"run `vibe --setup`" and must not call `authenticate` itself.

### Folder trust

**CONFIRMED.** A fresh temp directory was untrusted:
`_meta.workspace_trust.status == "untrusted"` in `session/new`. The trust
extension was not called.

**CHANGED.** Vibe still read `AGENTS.md` in that untrusted folder and answered
with its secret phrase (`agents-md.ndjson`). The plan said this was
unverified. Consequence: repository instructions can influence a worker even
in an untrusted folder. Document it for both profiles. They can also instruct
Vibe to do things the approval policy might otherwise resist; the allowlist
and approval policy are still the hard boundary.

### Client identity

**UNVERIFIED.** The probe sent `clientInfo.name = "maki-acp-probe"`; nothing in
the wire response reveals how Mistral attributes it. The plugin reports
`maki` with `tostring(maki.version())`. No spoofing.

## 3.4 maki

**UNVERIFIED.** The job API (`stdin = "pipe"`, `chansend`, `chanclose`) is not
in main yet; P1 implements it. The spike used a Python subprocess, not maki
jobs.

## Cost and timing

- `initialize` + `session/new`: 1.27–1.66 s per fresh process, including
  process spawn. There is no warm-process comparison; each measurement is a
  cold process start.
- One small turn: 2.6–5.3 s for a normal `end_turn`; 1.0 s when cancelled.
  The `grep-tool` run used 44.4k input tokens but still 5.3 s wall time.
- Token usage per turn: 19.9k–33.1k input tokens, 79–755 output tokens across
  the committed transcripts; one extra tool-search run reached 44.4k input
  tokens. The system prompt and tool definitions dominate.
- Billing: **NOT MEASURED.** The plan requires reading `/billing/budget`
  before and after a run large enough to move it, on the same account as the
  Vibe login, and repeating after 2026-12-01. That is deferred (P4.1).

## Implications for the plugin

- Advertise no fs, no terminal, no elicitation.
- Use `session/new` then `set_mode("ask")`; do not expect a mode notification.
- Match approvals through the earlier `tool_call` id, never select
  `allow_always*`.
- Reassemble the final reply from `agent_message_chunk` notifications; the
  `session/prompt` result carries only `stopReason` and `usage`.
- Set the tool allowlist through `VIBE_ENABLED_TOOLS` as a JSON array:
  - `read`: `["read_file","grep","todo"]`
  - `code`: `["read_file","grep","todo","write_file","edit","bash"]`
- In `read`, the allowlist denies writes and shell without prompting; still
  reject any approval that does arrive.
- In `code`, allow once for edits inside the worktree, reject outside, and
  allow shell only when configured.
- Treat a missing-key error at `session/new` as the login guidance path.
- `AGENTS.md` is read even when the folder is untrusted; say so in the docs.
- Kill the job after the prompt response or cancel; the process stays alive.
