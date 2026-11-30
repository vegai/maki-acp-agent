# maki / Vibe ACP implementation report

Date: 2026-11-30. Source plan: `~/git/maki-vibe-acp-plan.md`. Tasks:
`~/git/maki-vibe-acp-tasks.md` (plan review: 5 rounds, accepted with only
nits).

## Status

| Task | Status | Evidence |
|---|---|---|
| P0.1 scaffold | done | plugin repo, `just test-unit` |
| P0.2 policy evidence | partial | exact 2026-11-23 Reddit post not found; Mistral support quote (2026-11-25) recorded from a published package doc |
| P0.3 ACP spike | done | 11 sanitized transcripts; `docs/spike-findings.md` |
| P1.1–P1.4 job API | done | maki branch `feat/lua-job-stdin`, 1916 lib + 445 plugin-host tests pass |
| P2.1 plugin scaffold | done | config, tool registration, schema smoke |
| P2.2 JSON-RPC/ACP core | done | fake transport + unit tests |
| P2.3 job transport/session | done | fake ACP process through real maki jobs; live `vibe-acp` run |
| P2.4 read profile | done | 3-tool allowlist, reject approvals, output metadata |
| P2.5 code profile | done | git worktree, path containment, diff/untracked, shell opt-in |
| P2.6 failure paths | done | auth hint, crash/stderr, malformed, unknown method, timeouts, cancel |
| P2.7 fixtures/live test | done | `just test-job`, `just test-live` (real Vibe 3.1.5) |
| P2.8 plugin docs | done | README + evidence + spike findings |
| P2.9 verification | done with gaps | `test`/`test-job`/`test-live` pass; stylua/luau-analyze unavailable |
| P3.1 issue draft | done, not posted | `docs/upstream-issue.md` |
| P3.2 maki docs draft | done, not sent | `docs/maki-mistral-docs.patch`, applies to main |
| P3.3 report | this file | |

## Repositories and commits

maki (`~/git/maki`), branch `feat/lua-job-stdin`, based on `main` 86dcaac7:

- `b8f8b99a` feat(lua): add job stdin pipes and chansend/chanclose
- `eea3332c` fix(lua): wake parked stdin writes and cover close edges

plugin (`~/git/maki-acp-agent`), branch `main`, local git repo:

- `d80aab0` chore: scaffold maki-acp-agent
- `a3ca5fd` fix: align scaffold with task acceptance
- `c7ea3a2` docs: record ACP policy evidence
- `0d3421a` docs: note tool-gating caveat in policy evidence
- `0a3cdd0` feat(spike): ACP probe and findings
- `401ac04` test(spike): confirm ask against auto-approve default
- `0dfb0e2` fix(spike): reproducible redaction, cleanup, exact findings
- `829b0b6` feat: plugin config and acp tool registration
- `7ece7e3` fix: expose jsonrpc/transport seams and smoke the tool schema
- `37ba5d0` feat: ACP client, job transport, read and code profiles
- `ba8d825` fix: worktree cwd, exit race, path traversal and failure tests
- `859d76a` docs: install, profiles and security model
- `9020c38` fix: cancel seam, correlation errors and install guidance
- `96fa71e` docs: issue draft, Mistral patch and check gaps

Nothing was pushed, no GitHub issue/PR/repo was created, and no public claim
was sent.

## Verification

maki branch:

- `cargo fmt --all -- --check` pass
- `cargo clippy -p maki-lua --all-targets -- -D warnings` pass
- `cargo nextest run -p maki-lua --lib` 1916/1916
- `cargo nextest run -p maki-lua --test plugin_host` 445/445
- `cargo run -p maki-docgen -- --check` pass
- Full workspace suite not run; the maki-lua crate is the touched scope.

plugin:

- `just test-unit` pass (installed maki, fake transport)
- `just test-job` pass (built `target/debug/maki`, real job transport + fake
  ACP process, code worktree)
- `just test-live` pass (real `vibe-acp` 3.1.5, one read-profile prompt)
- `shellcheck tests/run.sh` pass; `python3 -m py_compile` pass
- `stylua 2.6.0` rejects the Luau syntax config; `luau-analyze` not installed.
  These checks remain for maki's dev shell.

Spike facts that changed the plan:

- `VIBE_ENABLED_TOOLS` must be a JSON array; a comma list is ignored.
- Read allowlist names: `read_file`, `grep`, `todo`. Code adds `write_file`,
  `edit`, `bash`.
- Vibe reads `AGENTS.md` even in an untrusted folder.
- `set_mode("ask")` holds against both `accept-edits` and `auto-approve`
  defaults; it sends no mode notification.
- Final reply text only arrives in `agent_message_chunk` updates; the prompt
  response has `stopReason` and `usage`.
- A missing login fails at `session/new` with
  `-32000: Missing API key for mistral provider.`

## Blocked or deferred

- **Primary policy source**: the exact 2026-11-23 r/MistralAI post was not
  found. `docs/policy-evidence.md` records the search trail and a Mistral
  support answer dated 2026-11-25, quoted in a third-party package doc. The
  plugin docs use the cautious wording; no public claim was made.
- **Billing measurement after 2026-12-01**: not done (date and account access).
  This is P4.1 in the task file.
- **Publishing**: push, issue, PR, plugin repo creation and registration, and
  the docs PR are all left to the user.
- **`min_maki_version`**: not set; the job API is not in a released maki yet.
  Set it to the first release containing the API before publishing.
- **Live test cost**: the one live run used about 20k Vibe tokens.

## Decisions (2026-11-30)

1. **Repo layout:** the plugin is separate software: pure Lua, no maki core
   code, installed through `maki.pack.add`, with its own version and license.
   The only maki change is the upstream job API on `vegai/maki` branch
   `feat/lua-job-stdin`. If you prefer one repository, the plugin can be moved
   to another branch under `vegai/maki`, but then it is a fork addition rather
   than a third-party plugin. Not moved without confirmation.
2. **Upstream issue/PR:** postponed until the plugin has had the planned
   reviews and testing. The drafts and commands below stay ready.
3. **`allow_shell`:** per-agent, as implemented. It is not a per-call argument.
   A per-call argument would let the model choose the shell gate; that decision
   belongs to the user's configuration.
4. **Billing:** left to the Mistral provider's `/usage`. The plugin does not
   read `/billing/budget`; it reports the ACP turn's token usage instead.
5. **Policy:** a written support question is drafted in
   `docs/support-question.md`; it is not a blocker. The cautious evidence and
   docs wording stay until a direct answer arrives.

## Exact commands to publish / finish (postponed)

maki job API PR:

```sh
cd ~/git/maki
git push -u origin feat/lua-job-stdin
gh pr create --repo tontinton/maki --base main --head vegai:feat/lua-job-stdin \
  --title 'feat(lua): add job stdin pipes and chansend/chanclose 🤖🤖🤖' \
  --body-file ~/git/maki-acp-agent/docs/upstream-issue.md
```

Upstream issue (optional if the PR carries the proposal):

```sh
gh issue create --repo tontinton/maki \
  --title 'Lua job API: stdin pipes for ACP clients' \
  --body-file ~/git/maki-acp-agent/docs/upstream-issue.md
```

Plugin repo:

```sh
cd ~/git/maki-acp-agent
gh repo create vegai/maki-acp-agent --public --source . --remote origin --push
```

Create the plugin repository before posting the upstream issue or sending the
docs PR, because both link it. Then update the README's `maki.pack.add` source
and the draft issue link if the repository name changes, and set
`min_maki_version` in `plugin.toml`.

After 2026-12-01, with a measured `/billing/budget` before/after:

```sh
cd ~/git/maki
git apply ~/git/maki-acp-agent/docs/maki-mistral-docs.patch
cargo run -p maki-docgen
# review, branch, push, open the docs PR
```

## Remaining questions

1. Confirm the plugin stays a separate repo (`vegai/maki-acp-agent`) rather
   than moving under `vegai/maki`. The design and upstream CONTRIBUTING both
   point to a separate third-party plugin.
2. When the reviews are done, publish as `vegai/maki-acp-agent` (MIT), or
   another name/owner?
