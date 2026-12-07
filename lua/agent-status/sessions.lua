-- Reads the state files the hooks write, keeps the list of live sessions, and links each one
-- to the Neovim terminal buffer it runs in.
local config = require("agent-status.config")

local M = {}

---@class AgentSession
---@field session string
---@field state "busy"|"waiting"|"done"
---@field time integer  seconds since the epoch of the last event
---@field cwd string
---@field pids integer[]
---@field agent integer  pid of the Claude process, 0 when unknown
---@field buf integer?  the terminal buffer, when the session runs in this Neovim
---@field label string
---@field since integer  when it entered its current state, by this Neovim's clock

---@type AgentSession[]
M.list = {}

local seen_done = {} -- session id -> event time of the "done" the user has looked at
local entered = {} -- session id -> { state, since }
local labels = {} -- cwd -> { text, at }

local function alive(pid)
  if not pid or pid <= 0 then
    return nil
  end
  local ok, err = vim.uv.kill(pid, 0)
  -- EPERM means the process exists but belongs to someone else.
  return ok == 0 or (err ~= nil and err:find("EPERM") ~= nil)
end

local function read(path)
  local fd = io.open(path, "r")
  if not fd then
    return nil
  end
  local text = fd:read("*a")
  fd:close()
  return text
end

-- Repository and branch of a folder, read with git in the background and kept for a minute.
local function branch_label(cwd)
  local hit = labels[cwd]
  local now = vim.uv.now()
  if hit and now - hit.at < 60000 then
    return hit.text
  end
  local fallback = vim.fn.fnamemodify(cwd, ":t")
  labels[cwd] = { text = hit and hit.text or fallback, at = now }
  if vim.fn.isdirectory(cwd) == 0 then
    return labels[cwd].text
  end
  vim.system({ "git", "-C", cwd, "rev-parse", "--show-toplevel", "--abbrev-ref", "HEAD" }, { text = true }, function(res)
    if res.code ~= 0 then
      return
    end
    local top, branch = res.stdout:match("^(.-)\n(.-)\n")
    if not top then
      return
    end
    local text = vim.fn.fnamemodify(top, ":t")
    if branch ~= "" and branch ~= "HEAD" then
      text = text .. " · " .. branch
    end
    labels[cwd] = { text = text, at = vim.uv.now() }
  end)
  return labels[cwd].text
end

local function terminal_buffers()
  local by_pid = {}
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_loaded(buf) and vim.bo[buf].buftype == "terminal" then
      local pid = vim.b[buf].terminal_job_pid
      if pid then
        by_pid[pid] = buf
      end
    end
  end
  return by_pid
end

--- Reads the folder again. Returns the sessions whose state changed since the last scan.
---@return AgentSession[]
function M.scan()
  local opts = config.options
  local dir = opts.dir
  local now = os.time()
  local by_pid = terminal_buffers()
  local list, changed, live = {}, {}, {}

  local handle = vim.uv.fs_scandir(dir)
  while handle do
    local name, kind = vim.uv.fs_scandir_next(handle)
    if not name then
      break
    end
    local id = name:match("^([%w_-]+)%.json$")
    if id and kind ~= "directory" then
      local path = vim.fs.joinpath(dir, name)
      local ok, data = pcall(vim.json.decode, read(path) or "")
      if ok and type(data) == "table" and data.state then
        local agent_alive = alive(data.agent)
        local stale = now - (tonumber(data.time) or 0) > opts.stale_minutes * 60
        if agent_alive == false then
          -- Claude exited without a SessionEnd: the file is ours to remove.
          os.remove(path)
          os.remove(vim.fs.joinpath(dir, id .. ".pids"))
          os.remove(vim.fs.joinpath(dir, id .. ".topic"))
        elseif agent_alive or not stale or data.state == "waiting" then
          ---@type AgentSession
          local s = {
            session = id,
            state = data.state,
            time = tonumber(data.time) or 0,
            cwd = data.cwd or "",
            pids = data.pids or {},
            agent = tonumber(data.agent) or 0,
          }
          for _, pid in ipairs(s.pids) do
            if by_pid[pid] then
              s.buf = by_pid[pid]
              break
            end
          end
          if s.state == "done" and seen_done[id] and seen_done[id] >= s.time then
            s.state = "seen"
          end
          local topic = opts.label == "topic" and read(vim.fs.joinpath(dir, id .. ".topic"))
          s.label = (topic and topic ~= "") and topic or branch_label(s.cwd)
          local prev = entered[id]
          if not prev or prev.state ~= s.state then
            entered[id] = { state = s.state, since = now }
            changed[#changed + 1] = s
          end
          s.since = entered[id].since
          live[id] = true
          list[#list + 1] = s
        end
      end
    end
  end
  for id in pairs(entered) do
    if not live[id] then
      entered[id] = nil
      seen_done[id] = nil
    end
  end

  -- Waiting first, longest wait first; then busy, done, and sessions already seen.
  local rank = { waiting = 1, busy = 2, done = 3, seen = 4 }
  table.sort(list, function(a, b)
    if rank[a.state] ~= rank[b.state] then
      return rank[a.state] < rank[b.state]
    end
    return a.since < b.since
  end)
  M.list = list
  return changed
end

--- Marks a finished session as seen, so it stops showing as "done".
function M.mark_seen(buf)
  for _, s in ipairs(M.list) do
    if s.buf == buf and s.state == "done" then
      seen_done[s.session] = s.time
      return true
    end
  end
  return false
end

---@return AgentSession?
function M.for_buf(buf)
  for _, s in ipairs(M.list) do
    if s.buf == buf then
      return s
    end
  end
end

return M
