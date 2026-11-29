# Policy evidence: ACP through `vibe-acp`

Checked 2026-11-29. This file records what was found, where, and what it does
not establish. It is not legal advice.

## Target source

The source plan names a 2026-11-23 r/MistralAI post with the wording
"Mistral harnesses via ACP with third-party tools".

**Not located.** Search attempts on 2026-11-29:

- Exa: exact phrase, `site:reddit.com/r/MistralAI ACP third-party`, and
  `MistralAI subreddit ACP harness billing allowance November 2026`.
- DuckDuckGo HTML and Bing: exact-phrase and site-restricted variants.
- Reddit search JSON and HTML: HTTP 403 or bot interstitials; no usable
  results. Redlib/SafeReddit mirrors: rate-limited, Anubis challenge, or gone.
- PullPush Reddit API: HTTP 429.
- GitHub code/issues search for the phrase: no hit.

The 2026-11-23 post may be a comment inside a thread rather than a submission,
or may not be indexed. Do not quote it as found.

## Found instead: a Mistral support answer, quoted in a published package

Source: `@juanbenjumea/pi-vibe-acp` 0.3.0, `docs/metering.md`
<https://cdn.jsdelivr.net/npm/@juanbenjumea/pi-vibe-acp@0.3.0/docs/metering.md>
(accessed 2026-11-29).

The document says Mistral support answered on 2026-11-25 (Bastien, by email).
The quoted answer:

> The answer is (a): an ACP session served by vibe-acp keeps drawing from your
> Vibe allowance after December 1. Using Mistral's own Vibe agent through ACP
> inside another editor is allowed. The client name and version your editor
> declares don't change that. What matters is that Vibe is the agent, so the
> same vibe-acp session counts the same way whichever editor launched it.
> vibe -p counts the same way: headless mode is still the Vibe CLI, so
> scripting it doesn't move it to the API allowance. If any of your usage goes
> through another tool that calls the models with your Vibe key directly, only
> that part moves to the €25.50 API allowance from December 1.

The same document quotes Mistral's 2026-11-24 notice: from 2026-12-01, usage
through "non-Mistral products, such as third-party coding tools or harnesses"
counts against the monthly free API allowance instead of the Vibe allowance,
while "dedicated Vibe usage in Mistral products is unaffected".

## Corroboration

`ANierbeck/pi-mistral-bridge` README (accessed 2026-11-29) states Mistral
accepts "Mistral harnesses via ACP with third-party tools" and bills the Vibe
allowance when driving `vibe-acp`
<https://github.com/ANierbeck/pi-mistral-bridge>. The project says it is
verified against `vibe-acp` 3.1.4 and drives whatever `vibe-acp` is installed.
It gives no primary link either. Its own "Policy note (honest risk)" says
Mistral does not explicitly say whether a session with Vibe's builtin tools
disabled still qualifies, and that provider mode may stop being permitted.

## What this establishes

- ACP sessions served by Mistral's own `vibe-acp` are treated as Vibe usage,
  not third-party API usage, per a support answer dated 2026-11-25.
- The ACP client's declared name and version are not what decides the bucket;
  the agent making the model call is.
- `vibe -p` is in the same bucket.

## What this does not establish

- The exact wording, author, or URL of the 2026-11-23 r/MistralAI post.
- That the support answer is a published policy rather than a support
  statement; it may change, and the quoted source is a third-party package
  document, not the email itself.
- The billing result for this plugin specifically. Cross-check the account
  dashboard after 2026-12-01, as the source document recommends.
- Any permission from Mistral to use the `maki` name, or any allowance beyond
  the user's own plan.
- That narrowing Vibe's tool set (the plugin's `read` profile) leaves the
  support answer unchanged. The corroborating bridge project flags this same
  gap: Mistral has not said whether a session with Vibe's builtin tools
  disabled still qualifies.

## Text rule for the plugin

Until the primary post or a direct Mistral statement is available, the plugin
docs say "Mistral support has stated that ACP sessions served by `vibe-acp`
stay on the Vibe allowance" and link this file. Do not claim a public policy or
a specific allowance amount.
