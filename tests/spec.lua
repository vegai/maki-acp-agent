local Config = require("maki_acp.config")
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

th.report()
print("ACP_SPEC_DONE")
