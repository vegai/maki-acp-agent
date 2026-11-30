local Client = require("maki_acp.client")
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

th.report()
print("ACP_JOB_SPEC_DONE")
