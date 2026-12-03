local Client = require("maki_acp.client")
local Worktree = require("maki_acp.worktree")
local th = require("helpers")

local function run(command, cwd)
  local id = assert(maki.fn.jobstart(command, { cwd = cwd, scope = "plugin" }))
  local result = assert(maki.fn.jobwait(id))
  return result
end

th.case("a_real_job_transport_completes_a_turn", function()
  local out = Client.run(
    { task = "say hi" },
    {},
    { agent = "fake", command = "python3 @FAKE_AGENT@", profile = "read", allow_shell = false },
    nil,
    { scope = "plugin" }
  )
  th.eq(out.is_error, false, out.llm_output)
  th.has(out.llm_output, "fake reply")
end)

th.case("the_code_profile_uses_and_removes_a_worktree", function()
  local dir = "/tmp/maki-acp-code-" .. os.time() .. "-" .. math.random(100000, 999999)
  assert(maki.fs.mkdir(dir, { parents = true }))
  assert(maki.fs.write(dir .. "/probe.txt", "probe\n"))
  assert(run("git init -q", dir).exit_code == 0)
  assert(run("git add probe.txt", dir).exit_code == 0)
  assert(run("git -c user.name=t -c user.email=t@t commit -qm init", dir).exit_code == 0)

  local ran, out = pcall(Client.run,
    { task = "say hi" },
    {},
    { agent = "fake", command = "python3 @FAKE_AGENT@", profile = "code", allow_shell = false },
    nil,
    { scope = "plugin", cwd = dir }
  )
  maki.fs.rm(dir, { recursive = true, force = true })
  assert(ran, out)
  th.eq(out.is_error, false, out.llm_output)
  th.has(out.llm_output, "isolated git worktree")
end)

th.case("the_code_profile_refuses_a_repo_without_commits", function()
  local dir = "/tmp/maki-acp-nocommit-" .. os.time() .. "-" .. math.random(100000, 999999)
  assert(maki.fs.mkdir(dir, { parents = true }))
  assert(run("git init -q", dir).exit_code == 0)
  local out = Client.run(
    { task = "say hi" },
    {},
    { agent = "fake", command = "python3 @FAKE_AGENT@", profile = "code", allow_shell = false },
    nil,
    { scope = "plugin", cwd = dir }
  )
  maki.fs.rm(dir, { recursive = true, force = true })
  th.eq(out.is_error, true, out.llm_output)
  th.has(out.llm_output, "at least one commit")
end)

th.case("the_code_diff_includes_new_files", function()
  local dir = "/tmp/maki-acp-diff-" .. os.time() .. "-" .. math.random(100000, 999999)
  assert(maki.fs.mkdir(dir, { parents = true }))
  assert(maki.fs.write(dir .. "/probe.txt", "probe\n"))
  assert(run("git init -q", dir).exit_code == 0)
  assert(run("git add probe.txt", dir).exit_code == 0)
  assert(run("git -c user.name=t -c user.email=t@t commit -qm init", dir).exit_code == 0)

  local worktree = assert(Worktree.create(dir, "plugin"))
  assert(maki.fs.write(worktree.dir .. "/new.txt", "hello new\n"))
  local collected = Worktree.diff(worktree, "plugin")
  Worktree.remove(worktree, dir, "plugin")
  maki.fs.rm(dir, { recursive = true, force = true })
  th.has(collected.diff, "new.txt")
  th.has(collected.diff, "+hello new")
end)


th.case("a_read_run_against_another_agent_is_isolated", function()
  local dir = "/tmp/maki-acp-read-" .. os.time() .. "-" .. math.random(100000, 999999)
  assert(maki.fs.mkdir(dir, { parents = true }))
  assert(run("git init -q", dir).exit_code == 0)
  assert(run("git -c user.name=t -c user.email=t@t commit -q --allow-empty -m init", dir).exit_code == 0)
  local out = Client.run(
    { task = "say hi" },
    {},
    { agent = "other", command = "python3 @FAKE_AGENT@", profile = "read", allow_shell = false },
    nil,
    { scope = "plugin", cwd = dir }
  )
  maki.fs.rm(dir, { recursive = true, force = true })
  th.eq(out.is_error, false, out.llm_output)
  th.has(out.llm_output, "isolated worktree")
end)


th.report()
print("ACP_JOB_SPEC_DONE")
