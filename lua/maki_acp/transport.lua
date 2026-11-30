local M = {}

M.__index = M

M.DEFAULT_SCOPE = "task"

local JOB_WAIT_TIMEOUT_ERR = "jobwait: timed out"
local JOB_UNWAITABLE_ERR = "jobwait: unknown job id or already waited"
local STDERR_TAIL_LINES = 20
local MAX_LINE_BYTES = 4 * 1024 * 1024

function M.new()
  return setmetatable({ stderr_lines = {} }, M)
end

function M:start(command, cwd, env, opts)
  local id, err = maki.fn.jobstart(command, {
    stdin = "pipe",
    cwd = cwd,
    env = env,
    scope = (opts or {}).scope or M.DEFAULT_SCOPE,
    max_line_bytes = MAX_LINE_BYTES,
    on_stdout = function(_, line)
      if self.on_line then
        self.on_line(line)
      end
    end,
    on_stderr = function(_, line)
      table.insert(self.stderr_lines, line)
      if #self.stderr_lines > STDERR_TAIL_LINES then
        table.remove(self.stderr_lines, 1)
      end
    end,
    on_exit = function(_, code)
      self.exited = true
      self.exit_code = code
    end,
  })
  if not id then
    return nil, err
  end
  self.job_id = id
  self.command = command
  return self
end

function M:send(data)
  if not self.job_id then
    return nil, "transport is not running"
  end
  return maki.fn.chansend(self.job_id, data)
end

function M:pump(ms)
  if self.exited then
    return "exit"
  end
  local result, err = maki.fn.jobwait(self.job_id, ms)
  if result then
    self.exited = true
    self.exit_code = result.exit_code
    return "exit"
  end
  if err == JOB_WAIT_TIMEOUT_ERR then
    return "timeout"
  end
  if err == JOB_UNWAITABLE_ERR then
    return "exit"
  end
  return nil, err
end

function M:close_stdin()
  if self.job_id then
    maki.fn.chanclose(self.job_id, "stdin")
  end
end

function M:stop()
  if self.job_id then
    maki.fn.jobstop(self.job_id)
    self.job_id = nil
  end
end

function M:stderr_tail()
  return table.concat(self.stderr_lines, "\n")
end

return M
