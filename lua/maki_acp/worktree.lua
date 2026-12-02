local M = {}

local COMMAND_TIMEOUT_MS = 60 * 1000
local JOB_WAIT_TIMEOUT_ERR = "jobwait: timed out"
local TAIL_LINES = 1024
local UNIQUE_RANGE = 900000

local function shell_quote(value)
  return "'" .. tostring(value):gsub("'", "'\\''") .. "'"
end

local function run(command, cwd, scope)
  local id, err = maki.fn.jobstart(command, {
    cwd = cwd,
    scope = scope or "task",
    tail = TAIL_LINES,
  })
  if not id then
    return nil, err
  end
  local result, wait_err = maki.fn.jobwait(id, COMMAND_TIMEOUT_MS)
  if not result then
    if wait_err == JOB_WAIT_TIMEOUT_ERR then
      maki.fn.jobstop(id)
    end
    return nil, wait_err
  end
  return {
    stdout = result.stdout,
    stderr = result.stderr,
    exit_code = result.exit_code,
  }
end

local function first_line(text)
  return (text or ""):match("^%s*(.-)%s*$") or ""
end

function M.create(cwd, scope)
  local inside = run("git rev-parse --is-inside-work-tree", cwd, scope)
  if not inside or inside.exit_code ~= 0 or first_line(inside.stdout) ~= "true" then
    return nil, "not a git checkout"
  end
  local head = run("git rev-parse -q --verify HEAD", cwd, scope)
  if not head or head.exit_code ~= 0 then
    return nil, "the code profile needs a project with at least one commit"
  end
  local stash = run("git stash create", cwd, scope)
  local base = "HEAD"
  if stash and stash.exit_code == 0 and first_line(stash.stdout) ~= "" then
    base = first_line(stash.stdout)
  end

  local state = maki.env.state_dir()
  if not state then
    return nil, "cannot resolve maki's state directory"
  end
  local parent = state .. "/acp-worktrees"
  local ok, mkdir_err = maki.fs.mkdir(parent, { parents = true })
  if not ok then
    return nil, mkdir_err
  end
  local dir = string.format(
    "%s/%d-%d",
    parent,
    os.time(),
    math.random(UNIQUE_RANGE)
  )
  local added = run(
    "git worktree add --detach " .. shell_quote(dir) .. " " .. shell_quote(base),
    cwd,
    scope
  )
  if not added or added.exit_code ~= 0 then
    return nil, first_line(added and added.stderr) ~= "" and first_line(added.stderr) or "git worktree add failed"
  end
  return {
    dir = dir,
    base = base,
    create = added,
  }
end

function M.diff(worktree, scope)
  local dir = shell_quote(worktree.dir)
  run("git -C " .. dir .. " add -N .", worktree.dir, scope)
  local diff = run("git -C " .. dir .. " diff", worktree.dir, scope)
  return {
    diff = diff and diff.stdout or "",
    error = (diff and diff.exit_code ~= 0) and diff.stderr or nil,
  }
end

function M.remove(worktree, cwd, scope)
  local removed = run(
    "git -C " .. shell_quote(cwd) .. " worktree remove --force " .. shell_quote(worktree.dir),
    cwd,
    scope
  )
  if not removed or removed.exit_code ~= 0 then
    return nil, first_line(removed and removed.stderr) ~= "" and first_line(removed.stderr) or "git worktree remove failed"
  end
  return true
end

function M.render(result)
  local lines = {
    "The agent worked in an isolated git worktree.",
    "Apply the diff with `git apply`.",
    "",
    "Diff:",
    "```diff",
    result.diff:gsub("\n$", ""),
    "```",
  }
  if result.error then
    table.insert(lines, "")
    table.insert(lines, "git diff failed: " .. result.error)
  end
  return table.concat(lines, "\n")
end

return M
