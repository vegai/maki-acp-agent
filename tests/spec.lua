local Config = require("maki_acp.config")
local Client = require("maki_acp.client")
local JsonRpc = require("maki_acp.jsonrpc")
local Plugin = require("maki_acp")
local th = require("helpers")

th.case("config_defaults_are_read_safe", function()
  local opts = Config.options()
  th.eq(opts.agent, "vibe")
  th.eq(opts.command, "vibe-acp")
  th.eq(opts.profile, "read")
  th.eq(opts.allow_shell, false)
  th.eq(opts.keep_worktree, false)

  local ok, err = Config.validate(opts)
  th.eq(err, nil, "defaults must validate")
  th.eq(ok, opts, "validation returns the same table")

  Plugin.setup(opts)
end)

th.case("invalid_profile_is_rejected", function()
  local _, err = Config.validate({
    agent = "vibe",
    command = "vibe-acp",
    profile = "write",
    allow_shell = false,
    keep_worktree = false,
  })
  th.eq(err, 'profile must be "read" or "code"')
end)

th.case("invalid_config_fails_the_load", function()
  local ok = pcall(Plugin.setup, {
    agent = "vibe",
    command = "vibe-acp",
    profile = "write",
  })
  th.eq(ok, false)
end)

th.case("blank_agent_is_rejected", function()
  local _, err = Config.validate({
    agent = " ",
    command = "vibe-acp",
    profile = "read",
  })
  th.eq(err, "agent must be a non-blank string")
end)

th.case("profile_override_is_validated", function()
  local opts = { profile = "read" }
  th.eq(Config.profile(opts, "code"), "code")
  th.eq(Config.profile(opts, nil), "read")
  local ok, err = Config.profile(opts, "write")
  th.eq(ok, nil)
  th.eq(err, 'profile must be "read" or "code"')
end)

th.case("jsonrpc_round_trips_and_rejects_bad_lines", function()
  local encoded = JsonRpc.encode({ jsonrpc = "2.0", id = 1, method = "initialize" })
  local decoded, err = JsonRpc.decode(encoded)
  th.eq(err, nil)
  th.eq(decoded.method, "initialize")
  th.eq(decoded.id, 1)

  local bad, bad_err = JsonRpc.decode("")
  th.eq(bad, nil)
  th.eq(bad_err, "empty message")

  local sequence = { value = 0 }
  th.eq(JsonRpc.next_id(sequence), 1)
  th.eq(JsonRpc.next_id(sequence), 2)
end)

th.case("client_uses_the_injected_transport", function()
  local called = false
  local out = Client.run({ task = "x" }, {}, { profile = "read" }, {
    run = function(_, input, config)
      called = input.task == "x" and config.profile == "read"
      return "transport-ok"
    end,
  })
  th.eq(out, "transport-ok")
  th.eq(called, true)
end)

th.report()
print("ACP_SPEC_DONE")
