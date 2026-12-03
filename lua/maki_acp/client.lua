local JsonRpc = require("maki_acp.jsonrpc")
local Worktree = require("maki_acp.worktree")

local M = {}

M.__index = M

local PROTOCOL_VERSION = 1
local INIT_TIMEOUT_MS = 60 * 1000
local PROMPT_TIMEOUT_MS = 10 * 60 * 1000
local PUMP_MS = 25
local EMPTY_ARRAY = maki.json.decode("[]")

local function now_ms()
  if maki.uv.gettimeofday then
    local sec, usec = maki.uv.gettimeofday()
    return sec * 1000 + math.floor(usec / 1000)
  end
  return os.time() * 1000
end

function M.new(transport, opts)
  local self = setmetatable({
    transport = transport,
    opts = opts or {},
    next_id = 0,
    pending = {},
    responses = {},
    tool_calls = {},
    message_text = "",
    session_id = nil,
    init_timeout = (opts or {}).init_timeout_ms or INIT_TIMEOUT_MS,
    prompt_timeout = (opts or {}).prompt_timeout_ms or PROMPT_TIMEOUT_MS,
  }, M)
  transport.on_line = function(line)
    self:handle(line)
  end
  return self
end

function M:send(message)
  local line, err = JsonRpc.encode(message)
  if not line then
    return nil, err
  end
  return self.transport:send(line .. "\n")
end

function M:request(method, params)
  self.next_id = self.next_id + 1
  local id = self.next_id
  self.pending[id] = method
  local sent, err = self:send({
    jsonrpc = "2.0",
    id = id,
    method = method,
    params = params,
  })
  if not sent then
    self.pending[id] = nil
    return nil, err
  end
  return id
end

function M:notify(method, params)
  return self:send({ jsonrpc = "2.0", method = method, params = params })
end

function M:respond(id, result)
  return self:send({ jsonrpc = "2.0", id = id, result = result })
end

function M:respond_error(id, code, message)
  return self:send({
    jsonrpc = "2.0",
    id = id,
    error = { code = code, message = message },
  })
end

function M:handle(line)
  local message, err = JsonRpc.decode(line)
  if not message then
    self.last_error = err
    return nil, err
  end
  if message.id ~= nil and (message.result ~= nil or message.error ~= nil) then
    if self.pending[message.id] == nil then
      self.last_error = "unexpected response id " .. tostring(message.id)
      return nil, self.last_error
    end
    self.pending[message.id] = nil
    self.responses[message.id] = message
    return message
  end
  if message.method then
    if message.id ~= nil then
      return self:server_request(message)
    end
    return self:notification(message)
  end
  return nil, "message has no result, error or method"
end

function M:server_request(message)
  if message.method == "session/request_permission" then
    return self:respond(message.id, self:permission(message.params))
  end
  return self:respond_error(
    message.id,
    -32601,
    "method not found: " .. tostring(message.method)
  )
end

function M:permission(params)
  local options = params.options or {}
  local chosen = self.opts.permission and self.opts.permission(params, self) or "reject_once"
  for _, option in ipairs(options) do
    if option.kind == chosen then
      return { outcome = { outcome = "selected", optionId = option.optionId } }
    end
  end
  for _, option in ipairs(options) do
    if option.kind == "reject_once" or option.kind == "reject_always" then
      return { outcome = { outcome = "selected", optionId = option.optionId } }
    end
  end
  return { outcome = { outcome = "cancelled" } }
end

function M:notification(message)
  if message.method ~= "session/update" then
    self.last_method = message.method
    return message
  end
  local update = (message.params or {}).update or {}
  local kind = update.sessionUpdate
  if kind == "agent_message_chunk" then
    local content = update.content
    if type(content) == "table" and content.type == "text" and type(content.text) == "string" then
      self.message_text = self.message_text .. content.text
    end
  elseif kind == "tool_call" or kind == "tool_call_update" then
    local id = update.toolCallId
    if id then
      local row = self.tool_calls[id] or {}
      for key, value in pairs(update) do
        row[key] = value
      end
      self.tool_calls[id] = row
      if self.opts.on_tool then
        self.opts.on_tool(row, self)
      end
    end
  elseif kind == "usage_update" then
    self.usage = update.usage or update
  elseif kind == "current_mode_update" then
    self.mode = update.currentModeId
  end
  return message
end

function M:wait(id, timeout_ms)
  local deadline = now_ms() + (timeout_ms or PROMPT_TIMEOUT_MS)
  while self.pending[id] do
    if now_ms() >= deadline then
      self.pending[id] = nil
      local detail = self.last_error and (" (last bad line: " .. tostring(self.last_error) .. ")") or ""
      return nil, "timed out waiting for response" .. detail
    end
    local status, err = self.transport:pump(PUMP_MS)
    if not self.pending[id] then
      break
    end
    if status == "exit" then
      self.pending[id] = nil
      local code = self.transport.exit_code
      local tail = self.transport.stderr_tail and self.transport:stderr_tail() or ""
      return nil, "agent exited"
        .. (code and (" with code " .. tostring(code)) or "")
        .. (tail ~= "" and ("\n" .. tail) or "")
    end
    if not status and err then
      self.pending[id] = nil
      return nil, err
    end
  end
  local response = self.responses[id]
  if not response then
    return nil, "no response"
  end
  if response.error then
    local message = response.error.message or JsonRpc.encode(response.error) or "request failed"
    if response.error.code == -32000 then
      message = message .. self:auth_hint()
    end
    return nil, message
  end
  return response.result or {}
end

function M:auth_hint()
  local names = {}
  for _, method in ipairs((self.init and self.init.authMethods) or {}) do
    table.insert(names, method.name or method.id or "login")
  end
  local hint = "\nthe agent needs a login before this call"
  if #names > 0 then
    hint = hint .. " (" .. table.concat(names, ", ") .. ")"
  end
  return hint .. ". Sign in with the agent's own CLI, then retry."
end

function M:initialize()
  local id, err = self:request("initialize", {
    protocolVersion = PROTOCOL_VERSION,
    clientCapabilities = {
      fs = { readTextFile = false, writeTextFile = false },
      terminal = false,
    },
    clientInfo = { name = "maki", version = tostring(maki.version()) },
  })
  if not id then
    return nil, err
  end
  local result, wait_err = self:wait(id, self.init_timeout)
  if not result then
    return nil, wait_err
  end
  local version = result.protocolVersion
  if type(version) ~= "number" or version > PROTOCOL_VERSION then
    return nil, "unsupported protocol version " .. tostring(version)
  end
  self.init = result
  return result
end

function M:new_session(cwd)
  local id, err = self:request("session/new", {
    cwd = cwd,
    mcpServers = EMPTY_ARRAY,
  })
  if not id then
    return nil, err
  end
  local result, wait_err = self:wait(id, self.init_timeout)
  if not result then
    return nil, wait_err
  end
  if type(result.sessionId) ~= "string" then
    return nil, "session/new returned no session id"
  end
  self.session_id = result.sessionId
  self.session = result
  return result
end

function M:set_mode(mode)
  if not self.session_id then
    return nil, "no session"
  end
  local id, err = self:request("session/set_mode", {
    sessionId = self.session_id,
    modeId = mode,
  })
  if not id then
    return nil, err
  end
  return self:wait(id, self.init_timeout)
end

function M:prompt(text)
  if not self.session_id then
    return nil, "no session"
  end
  local id, err = self:request("session/prompt", {
    sessionId = self.session_id,
    prompt = { { type = "text", text = text } },
  })
  if not id then
    return nil, err
  end
  return self:wait(id, self.prompt_timeout)
end


function M:stop()
  self.transport:stop()
end

local function inside(path, root)
  if type(path) ~= "string" or type(root) ~= "string" then
    return false
  end
  if path == root then
    return true
  end
  if path:sub(1, 1) ~= "/" or path:sub(1, #root + 1) ~= root .. "/" then
    return false
  end
  for segment in path:sub(#root + 2):gmatch("[^/]+") do
    if segment == ".." then
      return false
    end
  end
  return true
end

local function permission_for(profile, config)
  return function(params, client)
    if profile == "read" then
      return "reject_once"
    end
    local tool = client.tool_calls[params.toolCall and params.toolCall.toolCallId]
    if not tool then
      return "reject_once"
    end
    if tool.kind == "read" then
      return "allow_once"
    end
    if tool.kind == "edit" then
      local raw = type(tool.rawInput) == "table" and tool.rawInput or {}
      local path = raw.filePath or raw.path or raw.file_path
      local root = client.cwd
      return inside(path, root) and "allow_once" or "reject_once"
    end
    if tool.kind == "execute" then
      if not config.allow_shell then
        return "reject_once"
      end
      return "allow_once"
    end
    return "reject_once"
  end
end

function M.run(input, ctx, config, transport, opts)
  if type(input.task) ~= "string" or input.task:match("^%s*$") then
    return { llm_output = "acp: task must be a non-blank string", is_error = true }
  end
  local profile = input.profile or config.profile
  if profile ~= "read" and profile ~= "code" then
    return { llm_output = 'acp: profile must be "read" or "code"', is_error = true }
  end
  local scope = (opts or {}).scope or "task"
  local cwd = (opts or {}).cwd or maki.uv.cwd()
  if not cwd then
    return { llm_output = "acp: cannot determine the working directory", is_error = true }
  end
  local isolated = profile == "code" or config.agent ~= "vibe"
  local worktree = nil
  local session_cwd = cwd
  if isolated then
    local created, create_err = Worktree.create(cwd, scope)
    if not created then
      return { llm_output = "acp: " .. tostring(create_err), is_error = true }
    end
    worktree = created
    session_cwd = worktree.dir
  end
  local env
  if config.agent == "vibe" then
    local tools = profile == "read"
      and { "read_file", "grep", "todo" }
      or { "read_file", "grep", "todo", "write_file", "edit", "bash" }
    local encoded, encode_err = maki.json.encode(tools)
    if not encoded then
      return { llm_output = "acp: cannot encode the tool list: " .. tostring(encode_err), is_error = true }
    end
    env = { VIBE_ENABLED_TOOLS = encoded }
  end

  transport = transport or require("maki_acp.transport").new()
  local started, start_err = transport:start(config.command, session_cwd, env, { scope = scope })
  if not started then
    local message = "acp: cannot start the agent: " .. tostring(start_err)
    if tostring(start_err):lower():find("no such file") or tostring(start_err):lower():find("not found") then
      message = message .. "\nInstall Mistral Vibe and run `vibe --setup`."
    end
    if worktree and not config.keep_worktree then
      Worktree.remove(worktree, cwd, scope)
    end
    return { llm_output = message, is_error = true }
  end

  local view = nil
  local on_tool = nil
  if ctx and ctx.live_buf then
    local ok, buf = pcall(maki.ui.buf)
    if ok and buf then
      view = buf
      pcall(function()
        ctx:live_buf(buf)
        buf:line({ { "acp " .. config.agent .. " " .. profile, "dim" } })
      end)
      on_tool = function(row)
        local label = row.title or row.kind
        if label then
          pcall(function()
            view:line({ { tostring(label), "dim" } })
          end)
        end
      end
    end
  end
  local client = M.new(transport, {
    permission = permission_for(profile, config),
    on_tool = on_tool,
    init_timeout_ms = (opts or {}).init_timeout_ms,
    prompt_timeout_ms = (opts or {}).prompt_timeout_ms,
  })
  client.cwd = session_cwd
  local cancelled = false
  local register_cancel = (opts or {}).cancel_hook or maki.async.on_cancel
  pcall(register_cancel, function(reason)
    cancelled = reason or "cancelled"
    -- Hooks run on the cancelling task, which owns the job, and chansend is
    -- async, so stop the job instead of a graceful session/cancel.
    transport:stop()
    if worktree and not config.keep_worktree then
      Worktree.remove(worktree, cwd, scope)
      worktree = nil
    end
  end)
  local ok, result = pcall(function()
    local init, err = client:initialize()
    if not init then
      error(err, 0)
    end
    local session, session_err = client:new_session(session_cwd)
    if not session then
      error(session_err, 0)
    end
    -- Modes are agent-declared and optional, so a refusal is not fatal.
    client:set_mode("ask")
    local response, prompt_err = client:prompt(input.task)
    if not response then
      error(prompt_err, 0)
    end
    if response.stopReason == "cancelled" then
      error("cancelled", 0)
    end
    local usage = response.usage and response.usage.totalTokens
    local suffix = string.format(
      "\n\n[acp %s %s%s]",
      config.agent,
      profile,
      usage and (" " .. tostring(usage) .. " tokens") or ""
    )
    return {
      llm_output = (client.message_text ~= "" and client.message_text or "(no reply)") .. suffix,
      profile = profile,
      agent = config.agent,
      usage = response.usage,
      is_error = false,
    }
  end)

  client:stop()
  if cancelled then
    if worktree and not config.keep_worktree then
      Worktree.remove(worktree, cwd, scope)
    end
    return { llm_output = "acp: " .. tostring(cancelled), is_error = true }
  end
  if not ok then
    local message = "acp: " .. tostring(result)
    if message:find("Missing API key", 1, true) then
      message = message .. "\nRun `vibe --setup` to sign in to Vibe."
    end
    if message:find("with code 127", 1, true) or message:find("command not found", 1, true) then
      message = message .. "\nInstall Mistral Vibe and run `vibe --setup`."
    end
    if worktree and not config.keep_worktree then
      Worktree.remove(worktree, cwd, scope)
    end
    return { llm_output = message, is_error = true }
  end
  if worktree then
    local note
    if profile == "code" then
      note = Worktree.render(Worktree.diff(worktree, scope))
    else
      note = "Ran in an isolated worktree to keep the read profile read-only."
    end
    if config.keep_worktree then
      note = "Worktree kept at " .. worktree.dir .. "\n\n" .. note
    else
      local removed, remove_err = Worktree.remove(worktree, cwd, scope)
      if not removed then
        note = "Worktree kept at " .. worktree.dir .. " (remove failed: " .. tostring(remove_err) .. ")\n\n" .. note
      elseif profile ~= "code" then
        note = note .. " Anything it wrote was discarded."
      end
    end
    result.llm_output = (result.llm_output or "") .. "\n\n" .. note
  end
  return result
end

M.permission_for = permission_for

return M
