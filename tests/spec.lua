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

end)

local function fake_transport(script)
  local transport = { sent = {}, queue = {} }
  function transport:start(command, cwd, env, opts)
    self.command = command
    self.cwd = cwd
    self.env = env
    self.opts = opts
    return self
  end
  function transport:send(line)
    local message = JsonRpc.decode(line)
    table.insert(self.sent, message)
    local replies = script(message, self)
    if replies then
      for _, reply in ipairs(replies) do
        local encoded = JsonRpc.encode(reply)
        if encoded then
          table.insert(self.queue, encoded)
        end
      end
    end
    return #line
  end
  function transport:pump()
    if self.crash then
      return "exit"
    end
    local line = table.remove(self.queue, 1)
    if line then
      self.on_line(line)
      return "line"
    end
    return "timeout"
  end
  function transport:stop()
    self.stopped = true
    self.crash = true
    self.exit_code = 0
  end
  function transport:stderr_tail()
    return self.stderr or ""
  end
  return transport
end

local function reply(message, result)
  return { { jsonrpc = "2.0", id = message.id, result = result } }
end

local function update(session_id, value)
  return {
    jsonrpc = "2.0",
    method = "session/update",
    params = { sessionId = session_id, update = value },
  }
end

local function acp_script(message, transport)
  if message.method == "initialize" then
    return reply(message, { protocolVersion = 1, agentCapabilities = {}, authMethods = {} })
  elseif message.method == "session/new" then
    return reply(message, { sessionId = "s1" })
  elseif message.method == "session/set_mode" then
    th.eq(message.params.modeId, "ask")
    return reply(message, {})
  elseif message.method == "session/prompt" then
    transport.prompt_id = message.id
    return {
      update("s1", { sessionUpdate = "agent_message_chunk", content = { type = "text", text = "hello " } }),
      update("s1", { sessionUpdate = "agent_message_chunk", content = { type = "text", text = "world" } }),
      { jsonrpc = "2.0", id = message.id, result = { stopReason = "end_turn" } },
    }
  end
end

th.case("client_runs_a_turn_over_an_injected_transport", function()
  local transport = fake_transport(acp_script)
  local out = Client.run({ task = "do it" }, {}, {
    agent = "vibe",
    command = "fake-acp",
    profile = "read",
    allow_shell = false,
  }, transport)
  th.eq(out.is_error, false, out.llm_output)
  th.has(out.llm_output, "hello world")
  th.eq(transport.command, "fake-acp")
  th.eq(transport.stopped, true)
  th.eq(transport.sent[1].method, "initialize")
  th.eq(transport.sent[1].params.clientInfo.name, "maki")
  th.eq(transport.sent[1].params.clientCapabilities.terminal, false)
end)

th.case("read_profile_rejects_permission_requests", function()
  local transport
  transport = fake_transport(function(message, state)
    if message.method == "initialize" then
      return reply(message, { protocolVersion = 1 })
    elseif message.method == "session/new" then
      return reply(message, { sessionId = "s1" })
    elseif message.method == "session/set_mode" then
      return reply(message, {})
    elseif message.method == "session/prompt" then
      state.prompt_id = message.id
      return {
        {
          jsonrpc = "2.0",
          id = 99,
          method = "session/request_permission",
          params = {
            sessionId = "s1",
            toolCall = { toolCallId = "t1" },
            options = {
              { optionId = "allow_once", name = "Allow once", kind = "allow_once" },
              { optionId = "reject_once", name = "Deny", kind = "reject_once" },
            },
          },
        },
      }
    elseif message.id == 99 then
      th.eq(message.result.outcome.optionId, "reject_once")
      return reply({ id = state.prompt_id }, { stopReason = "end_turn" })
    end
  end)
  local out = Client.run({ task = "do it" }, {}, {
    agent = "vibe",
    command = "fake-acp",
    profile = "read",
    allow_shell = false,
  }, transport)
  th.eq(out.is_error, false, out.llm_output)
  th.has(out.llm_output, "(no reply)")
end)

th.case("missing_key_error_tells_the_user_to_set_up_vibe", function()
  local transport = fake_transport(function(message)
    if message.method == "initialize" then
      return {
        {
          jsonrpc = "2.0",
          id = message.id,
          error = { code = -32000, message = "Missing API key for mistral provider." },
        },
      }
    end
  end)
  local out = Client.run({ task = "x" }, {}, {
    agent = "vibe",
    command = "fake-acp",
    profile = "read",
    allow_shell = false,
  }, transport)
  th.eq(out.is_error, true)
  th.has(out.llm_output, "vibe --setup")
end)

th.case("agent_crash_reports_the_exit_and_stderr", function()
  local transport = fake_transport(function(message, state)
    if message.method == "initialize" then
      state.crash = true
      state.exit_code = 42
      state.stderr = "boom"
    end
  end)
  local out = Client.run({ task = "x" }, {}, {
    agent = "vibe",
    command = "fake-acp",
    profile = "read",
    allow_shell = false,
  }, transport)
  th.eq(out.is_error, true)
  th.has(out.llm_output, "with code 42")
  th.has(out.llm_output, "boom")
end)

th.case("malformed_lines_are_kept_for_diagnostics", function()
  local transport = fake_transport(function() end)
  local client = Client.new(transport, {})
  local message, err = client:handle("not json")
  th.eq(message, nil)
  th.eq(err, "invalid JSON: expected ident at line 1 column 2")
  th.has(client.last_error, "invalid JSON")
end)

th.case("code_profile_permissions_are_path_scoped", function()
  local client = {
    cwd = "/repo",
    tool_calls = {
      read = { kind = "read" },
      inside = { kind = "edit", rawInput = { filePath = "/repo/sub/file" } },
      dotdot = { kind = "edit", rawInput = { filePath = "/repo/../etc/passwd" } },
      outside = { kind = "edit", rawInput = { filePath = "/other/file" } },
      relative = { kind = "edit", rawInput = { filePath = "file" } },
      shell = { kind = "execute", rawInput = { command = "rm -rf /" } },
    },
  }
  local function decide(profile, allow_shell, id)
    return Client.permission_for(profile, { allow_shell = allow_shell })({
      toolCall = { toolCallId = id },
    }, client)
  end
  th.eq(decide("code", false, "read"), "allow_once")
  th.eq(decide("code", false, "inside"), "allow_once")
  th.eq(decide("code", false, "dotdot"), "reject_once")
  th.eq(decide("code", false, "outside"), "reject_once")
  th.eq(decide("code", false, "relative"), "reject_once")
  th.eq(decide("code", false, "shell"), "reject_once")
  th.eq(decide("code", true, "shell"), "allow_once")
  th.eq(decide("read", true, "read"), "reject_once")
end)

th.case("unknown_server_requests_get_method_not_found", function()
  local transport = fake_transport(function() end)
  local client = Client.new(transport, {})
  client:handle(JsonRpc.encode({
    jsonrpc = "2.0",
    id = 7,
    method = "fs/read_text_file",
    params = {},
  }))
  th.eq(transport.sent[1].id, 7)
  th.eq(transport.sent[1].error.code, -32601)
end)

th.case("prompt_timeout_is_injectable", function()
  local transport = fake_transport(function(message)
    if message.method == "initialize" then
      return reply(message, { protocolVersion = 1 })
    elseif message.method == "session/new" then
      return reply(message, { sessionId = "s1" })
    elseif message.method == "session/set_mode" then
      return reply(message, {})
    end
  end)
  local out = Client.run({ task = "x" }, {}, {
    agent = "vibe",
    command = "fake-acp",
    profile = "read",
    allow_shell = false,
  }, transport, { prompt_timeout_ms = 1 })
  th.eq(out.is_error, true)
  th.has(out.llm_output, "timed out")
end)

th.case("transport_default_scope_is_task", function()
  local Transport = require("maki_acp.transport")
  th.eq(Transport.DEFAULT_SCOPE, "task")
end)

th.case("unexpected_response_ids_are_reported", function()
  local transport = fake_transport(function() end)
  local client = Client.new(transport, {})
  local message, err = client:handle(JsonRpc.encode({
    jsonrpc = "2.0",
    id = 99,
    result = {},
  }))
  th.eq(message, nil)
  th.has(err, "unexpected response id 99")
end)

th.case("cancel_hook_stops_the_agent", function()
  local registered
  local transport
  transport = fake_transport(function(message)
    if message.method == "initialize" then
      return reply(message, { protocolVersion = 1 })
    elseif message.method == "session/new" then
      return reply(message, { sessionId = "s1" })
    elseif message.method == "session/set_mode" then
      return reply(message, {})
    elseif message.method == "session/prompt" then
      registered("cancelled")
    end
  end)
  local out = Client.run({ task = "x" }, {}, {
    agent = "vibe",
    command = "fake-acp",
    profile = "read",
    allow_shell = false,
  }, transport, {
    prompt_timeout_ms = 1000,
    cancel_hook = function(fn)
      registered = fn
    end,
  })
  th.eq(out.is_error, true)
  th.has(out.llm_output, "cancelled")
end)

th.case("exit_127_reports_install_guidance", function()
  local transport = fake_transport(function(message, state)
    if message.method == "initialize" then
      state.crash = true
      state.exit_code = 127
      state.stderr = "vibe-acp: command not found"
    end
  end)
  local out = Client.run({ task = "x" }, {}, {
    agent = "vibe",
    command = "fake-acp",
    profile = "read",
    allow_shell = false,
  }, transport)
  th.eq(out.is_error, true)
  th.has(out.llm_output, "Install Mistral Vibe")
end)

th.case("permission_kinds_pick_the_agents_option_id", function()
  local chosen
  local transport = fake_transport(function(message, state)
    if message.method == "initialize" then
      return reply(message, { protocolVersion = 1 })
    elseif message.method == "session/new" then
      return reply(message, { sessionId = "s1" })
    elseif message.method == "session/set_mode" then
      return reply(message, {})
    elseif message.method == "session/prompt" then
      state.prompt_id = message.id
      return {
        {
          jsonrpc = "2.0",
          id = 7,
          method = "session/request_permission",
          params = {
            sessionId = "s1",
            toolCall = { toolCallId = "t1" },
            options = {
              { optionId = "allow-abc", name = "Allow", kind = "allow_once" },
              { optionId = "deny-xyz", name = "Deny", kind = "reject_once" },
            },
          },
        },
      }
    elseif message.id == 7 then
      chosen = message.result.outcome.optionId
      return reply({ id = state.prompt_id }, { stopReason = "end_turn" })
    end
  end)
  local out = Client.run({ task = "do it" }, {}, {
    agent = "vibe",
    command = "fake-acp",
    profile = "read",
    allow_shell = false,
  }, transport)
  th.eq(out.is_error, false, out.llm_output)
  th.eq(chosen, "deny-xyz")
end)

th.case("a_refused_set_mode_is_not_fatal", function()
  local transport = fake_transport(function(message)
    if message.method == "initialize" then
      return reply(message, { protocolVersion = 1 })
    elseif message.method == "session/new" then
      return reply(message, { sessionId = "s1" })
    elseif message.method == "session/set_mode" then
      return { { jsonrpc = "2.0", id = message.id, error = { code = -32601, message = "no modes" } } }
    elseif message.method == "session/prompt" then
      return {
        update("s1", { sessionUpdate = "agent_message_chunk", content = { type = "text", text = "done" } }),
        { jsonrpc = "2.0", id = message.id, result = { stopReason = "end_turn" } },
      }
    end
  end)
  local out = Client.run({ task = "do it" }, {}, {
    agent = "vibe",
    command = "fake-acp",
    profile = "read",
    allow_shell = false,
  }, transport)
  th.eq(out.is_error, false, out.llm_output)
  th.has(out.llm_output, "done")
end)

th.case("a_newer_protocol_version_is_rejected", function()
  local transport = fake_transport(function(message)
    if message.method == "initialize" then
      return reply(message, { protocolVersion = 2 })
    end
  end)
  local out = Client.run({ task = "do it" }, {}, {
    agent = "vibe",
    command = "fake-acp",
    profile = "read",
    allow_shell = false,
  }, transport)
  th.eq(out.is_error, true, out.llm_output)
  th.has(out.llm_output, "unsupported protocol version")
end)


th.case("an_auth_required_error_names_the_login", function()
  local transport = fake_transport(function(message)
    if message.method == "initialize" then
      return reply(message, { protocolVersion = 1, authMethods = { { id = "login", name = "Vibe login" } } })
    elseif message.method == "session/new" then
      return { { jsonrpc = "2.0", id = message.id, error = { code = -32000, message = "authentication required" } } }
    end
  end)
  local out = Client.run({ task = "do it" }, {}, {
    agent = "vibe",
    command = "fake-acp",
    profile = "read",
    allow_shell = false,
  }, transport)
  th.eq(out.is_error, true, out.llm_output)
  th.has(out.llm_output, "needs a login")
  th.has(out.llm_output, "Vibe login")
end)

th.case("a_cancel_hook_stops_the_transport", function()
  local hook
  local transport = fake_transport(function(message)
    if message.method == "initialize" then
      return reply(message, { protocolVersion = 1 })
    elseif message.method == "session/new" then
      return reply(message, { sessionId = "s1" })
    elseif message.method == "session/set_mode" then
      return reply(message, {})
    elseif message.method == "session/prompt" then
      hook("cancelled")
    end
  end)
  local out = Client.run({ task = "do it" }, {}, {
    agent = "vibe",
    command = "fake-acp",
    profile = "read",
    allow_shell = false,
  }, transport, { cancel_hook = function(callback) hook = callback end })
  th.eq(out.is_error, true, out.llm_output)
  th.has(out.llm_output, "cancelled")
  th.eq(transport.stopped, true)
end)


th.report()
print("ACP_SPEC_DONE")
