-- agent-status.nvim: the state of every Claude Code session, in Neovim.
local config = require("agent-status.config")
local sessions = require("agent-status.sessions")
local ui = require("agent-status.ui")

local M = {}

local started = false
local watcher, poller, debounce
local notified = {} -- session id -> { since, reminded }

local function visible(buf)
  return buf ~= nil and vim.api.nvim_win_get_buf(0) == buf
end

local function notify_changes(changed)
  local opts = config.options
  if not opts.notify then
    return
  end
  for _, s in ipairs(changed) do
    if s.state == "waiting" and not visible(s.buf) then
      notified[s.session] = { since = s.since, reminded = false }
      vim.notify(s.label .. " is waiting for you", vim.log.levels.WARN, { title = "agent-status" })
    end
  end
  if opts.remind_after <= 0 then
    return
  end
  local now = os.time()
  for _, s in ipairs(sessions.list) do
    local n = notified[s.session]
    if s.state == "waiting" and n and n.since == s.since and not n.reminded and now - s.since >= opts.remind_after then
      n.reminded = true
      if not visible(s.buf) then
        vim.notify(s.label .. " is still waiting", vim.log.levels.WARN, { title = "agent-status" })
      end
    end
  end
end

--- Reads the session files again and redraws. Runs on every change in the folder and on the poll.
function M.refresh()
  local changed = sessions.scan()
  if config.options.clear_done_on_focus then
    local buf = vim.api.nvim_get_current_buf()
    local s = sessions.for_buf(buf)
    if s and s.state == "done" and vim.api.nvim_get_mode().mode == "t" then
      sessions.mark_seen(buf)
      changed = vim.list_extend(changed, sessions.scan())
    end
  end
  notify_changes(changed)
  if #changed > 0 then
    vim.cmd.redrawtabline()
    vim.cmd.redrawstatus({ bang = true })
    vim.api.nvim_exec_autocmds("User", { pattern = "AgentStatusChanged", modeline = false })
  end
end

local function schedule_refresh()
  if debounce then
    debounce:stop()
    debounce:start(50, 0, vim.schedule_wrap(M.refresh))
  end
end

local function start()
  if started then
    return
  end
  started = true
  local opts = config.options
  vim.fn.mkdir(opts.dir, "p")
  ui.highlights()
  debounce = vim.uv.new_timer()
  watcher = vim.uv.new_fs_event()
  if watcher then
    watcher:start(opts.dir, {}, function()
      schedule_refresh()
    end)
  end
  poller = vim.uv.new_timer()
  poller:start(0, opts.poll_ms, vim.schedule_wrap(M.refresh))

  local group = vim.api.nvim_create_augroup("AgentStatus", { clear = true })
  vim.api.nvim_create_autocmd("ColorScheme", { group = group, callback = ui.highlights })
  vim.api.nvim_create_autocmd({ "TermOpen", "TermClose", "BufWipeout" }, { group = group, callback = schedule_refresh })
  vim.api.nvim_create_autocmd("TermEnter", {
    group = group,
    callback = function(ev)
      if config.options.clear_done_on_focus and sessions.mark_seen(ev.buf) then
        M.refresh()
      end
    end,
  })
  vim.api.nvim_create_autocmd("VimLeavePre", {
    group = group,
    callback = function()
      for _, h in ipairs({ watcher, poller, debounce }) do
        if h and not h:is_closing() then
          h:close()
        end
      end
    end,
  })
end

--- Starts watching. Call it from your config; the commands also start it on first use.
---@param opts? table see `:help agent-status-config`
function M.setup(opts)
  config.set(opts)
  start()
  if config.options.tabline then
    vim.o.showtabline = 2
    vim.o.tabline = "%!v:lua.require'agent-status'.tabline()"
  end
end

--- Shows a session's terminal: its window if one is open, or a new tab.
---@param s AgentSession
function M.jump(s)
  if not s.buf or not vim.api.nvim_buf_is_valid(s.buf) then
    vim.notify(s.label .. " is not running in this Neovim (" .. s.cwd .. ")", vim.log.levels.INFO, { title = "agent-status" })
    return
  end
  local wins = vim.fn.win_findbuf(s.buf)
  if #wins > 0 then
    vim.api.nvim_set_current_win(wins[1])
  else
    vim.cmd("tab sbuffer " .. s.buf)
  end
  vim.cmd.startinsert()
end

local function age(seconds)
  if seconds < 60 then
    return seconds .. "s"
  elseif seconds < 3600 then
    return math.floor(seconds / 60) .. "m"
  end
  return math.floor(seconds / 3600) .. "h"
end

--- Lists every session, waiting ones first, and jumps to the one picked.
function M.pick()
  start()
  sessions.scan()
  if #sessions.list == 0 then
    vim.notify("No Claude Code sessions", vim.log.levels.INFO, { title = "agent-status" })
    return
  end
  local icons = config.options.icons
  local now = os.time()
  vim.ui.select(sessions.list, {
    prompt = "Claude Code sessions",
    format_item = function(s)
      local icon = icons[s.state] or " "
      local where = s.buf and "" or "  (not in this Neovim)"
      return string.format("%-3s %s  %s%s", icon, s.label, age(now - s.since), where)
    end,
  }, function(choice)
    if choice then
      M.jump(choice)
    end
  end)
end

--- Jumps to the session that has waited longest, then to the next one on each call.
function M.next()
  start()
  sessions.scan()
  local current = vim.api.nvim_get_current_buf()
  local waiting = vim.tbl_filter(function(s)
    return s.state == "waiting" and s.buf ~= nil
  end, sessions.list)
  if #waiting == 0 then
    vim.notify("No session is waiting", vim.log.levels.INFO, { title = "agent-status" })
    return
  end
  local pick = waiting[1]
  for i, s in ipairs(waiting) do
    if s.buf == current then
      pick = waiting[i % #waiting + 1]
      break
    end
  end
  M.jump(pick)
end

M.tabline = ui.tabline
M.statusline = ui.statusline
M.counts = ui.counts

--- The current sessions, for your own statusline or picker.
---@return AgentSession[]
function M.list()
  return sessions.list
end

return M
