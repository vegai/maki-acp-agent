local Config = require("maki_acp.config")

local M = {}

local SCHEMA = {
  type = "object",
  properties = {
    task = { type = "string", description = "The task to hand to the ACP agent." },
    profile = {
      type = "string",
      enum = { "read", "code" },
      description = "Override the configured profile for this call.",
    },
  },
  required = { "task" },
  additionalProperties = false,
}

local DESCRIPTION = [[Hand a task to an ACP agent, starting with Mistral Vibe.

The agent runs its own loop and tools. `read` keeps the live checkout and
rejects edits and shell commands. `code` works in a throwaway git worktree and
returns a diff to apply. The agent's own rules and approvals decide what
happens inside the task; maki's denied paths do not apply there.]]

function M.setup(options)
  local config, err = Config.validate(options or Config.options())
  if not config then
    maki.log.warn("acp: " .. err)
    return
  end

  maki.api.register_tool({
    name = "acp",
    description = DESCRIPTION,
    kind = "agent",
    schema = SCHEMA,
    permission = "run",
    permission_scopes = function(input)
      local profile = Config.profile(config, input.profile)
      return { scopes = { "acp:" .. config.agent .. ":" .. profile } }
    end,
    handler = function(input, ctx)
      local Client = require("maki_acp.client")
      return Client.run(input, ctx, config)
    end,
  })
  return M
end

return M
