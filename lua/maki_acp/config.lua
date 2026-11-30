local M = {}

local DEFAULTS = {
  agent = "vibe",
  command = "vibe-acp",
  profile = "read",
  allow_shell = false,
  keep_worktree = false,
}

local PROFILES = { read = true, code = true }

function M.options()
  return maki.api.register_options({
    agent = {
      type = "string",
      default = DEFAULTS.agent,
      desc = "Name shown in the permission scope and result.",
    },
    command = {
      type = "string",
      default = DEFAULTS.command,
      desc = "ACP agent command; a shell string, so a wrapper covers arguments.",
    },
    profile = {
      type = "string",
      default = DEFAULTS.profile,
      desc = '"read" for read-only tools, "code" for an isolated worktree.',
    },
    allow_shell = {
      type = "boolean",
      default = DEFAULTS.allow_shell,
      desc = "Allow shell commands in the code profile.",
    },
    keep_worktree = {
      type = "boolean",
      default = DEFAULTS.keep_worktree,
      desc = "Keep the code worktree after the call for inspection.",
    },
  })
end

function M.validate(opts)
  if type(opts.agent) ~= "string" or opts.agent:match("^%s*$") then
    return nil, "agent must be a non-blank string"
  end
  if type(opts.command) ~= "string" or opts.command:match("^%s*$") then
    return nil, "command must be a non-blank string"
  end
  if not PROFILES[opts.profile] then
    return nil, 'profile must be "read" or "code"'
  end
  return opts
end

function M.profile(opts, requested)
  if requested ~= nil and not PROFILES[requested] then
    return nil, 'profile must be "read" or "code"'
  end
  return requested or opts.profile
end

return M
