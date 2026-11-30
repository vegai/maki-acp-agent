# Support question draft (not sent)

To: Mistral support
Subject: ACP sessions served by vibe-acp from a third-party client after
2026-12-01

Hello,

We are integrating Mistral Vibe as a delegated worker in maki, an open-source
coding agent. The client starts the user's installed `vibe-acp`, runs one ACP
session, and lets Vibe use its own tools and approval policy. The client
identifies itself honestly in `initialize` as `maki` with its version and
advertises no filesystem, terminal or elicitation capabilities.

We have seen a support answer dated 2026-11-25 saying that an ACP session
served by `vibe-acp` keeps drawing from the Vibe allowance after December 1,
and that using Mistral's Vibe agent through ACP inside another editor is
allowed. We would like written confirmation for our case:

1. Does an ACP session served by `vibe-acp`, launched by a third-party client
   such as maki, continue to draw from the Vibe allowance after 2026-12-01?
2. Does the answer change if the client enables only `read_file`, `grep` and
   `todo` through `VIBE_ENABLED_TOOLS`, instead of Vibe's full tool set?
3. Does the answer change when the same user's maki provider also calls
   `api.mistral.ai` directly with the Vibe key, which the December change
   moves to the API allowance?
4. Is there a recommended way for a client to show the remaining Vibe
   allowance without reading `/billing/budget` itself?

We are not asking for a special allowance or a new integration. We want to
describe the behavior accurately in our documentation.

Thank you.
