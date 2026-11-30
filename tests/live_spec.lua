local Client = require("maki_acp.client")
local th = require("helpers")

th.case("real_vibe_acp_answers_a_prompt", function()
  local out = Client.run(
    { task = "Reply with exactly: ACP_LIVE_OK" },
    {},
    { agent = "vibe", command = "vibe-acp", profile = "read", allow_shell = false },
    nil,
    { scope = "plugin" }
  )
  th.eq(out.is_error, false, out.llm_output)
  th.has(out.llm_output, "ACP_LIVE_OK")
end)

th.report()
print("ACP_LIVE_SPEC_DONE")
