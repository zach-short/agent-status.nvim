-- Headless tests: nvim --headless -u NONE -i NONE --cmd "set rtp+=." -l tests/run.lua
local root = vim.fn.getcwd()
local dir = vim.fn.tempname()
vim.fn.mkdir(dir, "p")

local config = require("agent-status.config")
config.set({ dir = dir, poll_ms = 100000 })
local sessions = require("agent-status.sessions")
local status = require("agent-status")

local failures, count = 0, 0
local function test(name, fn)
  count = count + 1
  local ok, err = pcall(fn)
  if ok then
    print("ok   " .. name)
  else
    failures = failures + 1
    print("FAIL " .. name .. "\n     " .. tostring(err))
  end
end
local function eq(a, b, what)
  if a ~= b then
    error(string.format("%s: expected %s, got %s", what or "value", vim.inspect(b), vim.inspect(a)), 2)
  end
end

local function write(id, data)
  data.session = id
  data.time = data.time or os.time()
  data.cwd = data.cwd or "/tmp/project-" .. id
  data.pids = data.pids or {}
  data.agent = data.agent or 0
  local fd = assert(io.open(vim.fs.joinpath(dir, id .. ".json"), "w"))
  fd:write(vim.json.encode(data))
  fd:close()
end
local function clear()
  for name in vim.fs.dir(dir) do
    os.remove(vim.fs.joinpath(dir, name))
  end
  sessions.scan()
end
local function find(id)
  for _, s in ipairs(sessions.list) do
    if s.session == id then
      return s
    end
  end
end

local function terminal(cmd)
  vim.cmd("tabnew")
  cmd = cmd or { "sleep", "60" }
  if vim.fn.has("nvim-0.11") == 1 then
    vim.fn.jobstart(cmd, { term = true })
  else
    vim.fn.termopen(cmd)
  end
  return vim.api.nvim_get_current_buf(), vim.b.terminal_job_pid
end

local me = vim.uv.os_getpid()

test("reads a session file", function()
  clear()
  write("a1", { state = "busy", agent = me })
  sessions.scan()
  local s = assert(find("a1"), "session a1 listed")
  eq(s.state, "busy", "state")
  eq(s.label, "project-a1", "label falls back to the folder name")
end)

test("removes a session whose Claude process is gone", function()
  clear()
  write("dead", { state = "busy", agent = 999999 })
  sessions.scan()
  eq(find("dead"), nil, "dead session listed")
  eq(vim.uv.fs_stat(vim.fs.joinpath(dir, "dead.json")), nil, "file removed")
end)

test("drops a stale session with no known process, but keeps a waiting one", function()
  clear()
  local old = os.time() - 31 * 60
  write("stale", { state = "busy", time = old })
  write("stale-wait", { state = "waiting", time = old })
  sessions.scan()
  eq(find("stale"), nil, "stale busy session")
  assert(find("stale-wait"), "stale waiting session kept")
end)

test("sorts waiting sessions first", function()
  clear()
  write("b", { state = "busy", agent = me })
  write("w", { state = "waiting", agent = me })
  write("d", { state = "done", agent = me })
  sessions.scan()
  eq(sessions.list[1].session, "w", "first")
  eq(sessions.list[2].session, "b", "second")
  eq(sessions.list[3].session, "d", "third")
end)

test("links a session to its terminal buffer by pid", function()
  clear()
  local buf, pid = terminal()
  write("t1", { state = "busy", agent = me, pids = { 12345, pid } })
  sessions.scan()
  eq(find("t1").buf, buf, "buffer")
end)

test("tabline and statusline show the state", function()
  clear()
  local _, pid = terminal()
  write("t2", { state = "waiting", agent = me, pids = { pid } })
  sessions.scan()
  require("agent-status.ui").highlights()
  local line = status.tabline()
  assert(line:find("! project%-t2"), "tabline: " .. line)
  assert(line:find("AgentStatusTabWaiting"), "tabline highlight: " .. line)
  eq(status.statusline({ highlight = false }), "! 1", "statusline")
end)

test("notifies when a session starts to wait, but not while it is on screen", function()
  clear()
  local messages = {}
  local orig = vim.notify
  vim.notify = function(msg)
    messages[#messages + 1] = msg
  end
  local buf, pid = terminal()
  vim.cmd("tabnew")
  write("n1", { state = "waiting", agent = me, pids = { pid } })
  status.refresh()
  eq(#messages, 1, "messages while elsewhere")
  assert(messages[1]:find("is waiting"), messages[1])
  vim.api.nvim_set_current_buf(buf)
  write("n2", { state = "waiting", agent = me, pids = { pid } })
  status.refresh()
  vim.notify = orig
  eq(#messages, 1, "no message for the session on screen")
end)

test("next goes to the waiting session", function()
  clear()
  local buf, pid = terminal()
  vim.cmd("tabnew")
  write("x1", { state = "waiting", agent = me, pids = { pid } })
  write("x2", { state = "busy", agent = me })
  status.next()
  eq(vim.api.nvim_get_current_buf(), buf, "current buffer")
  vim.cmd("stopinsert")
end)

test("a done session that was looked at stops counting as done", function()
  clear()
  local buf, pid = terminal()
  write("s1", { state = "done", agent = me, pids = { pid } })
  sessions.scan()
  eq(status.counts().done, 1, "done before")
  assert(sessions.mark_seen(buf), "marked")
  sessions.scan()
  eq(status.counts().done, 0, "done after")
  write("s1", { state = "done", agent = me, pids = { pid }, time = os.time() + 5 })
  sessions.scan()
  eq(status.counts().done, 1, "a later done counts again")
end)

test("the hook, run inside a Neovim terminal, links to that terminal", function()
  clear()
  local hook = vim.fs.joinpath(root, "scripts", "agent-status-hook.sh")
  local cmd = string.format(
    [[printf '%%s' '{"session_id":"live-1","cwd":"%s","hook_event_name":"PreToolUse"}' | AGENT_STATUS_DIR='%s' '%s' busy; sleep 60]],
    root,
    dir,
    hook
  )
  local buf = terminal({ "sh", "-c", cmd })
  assert(vim.wait(5000, function()
    return vim.uv.fs_stat(vim.fs.joinpath(dir, "live-1.json")) ~= nil
  end, 50), "the hook wrote no file")
  sessions.scan()
  local s = assert(find("live-1"), "session listed")
  eq(s.buf, buf, "buffer")
  eq(s.state, "busy", "state")
  assert(s.agent > 0, "agent pid found")
end)

test("the hook removes the files on end", function()
  local hook = vim.fs.joinpath(root, "scripts", "agent-status-hook.sh")
  vim.system({ "sh", "-c", string.format([[printf '{"session_id":"live-1"}' | AGENT_STATUS_DIR='%s' '%s' end]], dir, hook) }):wait()
  eq(vim.uv.fs_stat(vim.fs.joinpath(dir, "live-1.json")), nil, "json")
  eq(vim.uv.fs_stat(vim.fs.joinpath(dir, "live-1.pids")), nil, "pids")
end)

test("the commands exist", function()
  vim.cmd("runtime plugin/agent-status.lua")
  eq(vim.fn.exists(":AgentStatus"), 2, ":AgentStatus")
  eq(vim.fn.exists(":AgentStatusNext"), 2, ":AgentStatusNext")
end)

test("checkhealth runs", function()
  vim.cmd("checkhealth agent-status")
  local report = vim.api.nvim_get_current_buf()
  assert(vim.wait(5000, function()
    return vim.bo[report].filetype == "checkhealth"
  end, 10), "timed out waiting for the health report")
  local text = table.concat(vim.api.nvim_buf_get_lines(report, 0, -1, false), "\n")
  assert(text:find("Session folder"), text)
end)

print(string.format("\n%d tests, %d failed", count, failures))
vim.fn.delete(dir, "rf")
os.exit(failures == 0 and 0 or 1)
