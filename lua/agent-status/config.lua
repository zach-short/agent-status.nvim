local M = {}

local cache = vim.env.XDG_CACHE_HOME or vim.fs.joinpath(vim.env.HOME or "", ".cache")

---@class AgentStatusConfig
M.defaults = {
  dir = vim.env.AGENT_STATUS_DIR or vim.fs.joinpath(cache, "agent-status"),
  icons = { busy = "*", waiting = "!", done = "ok" },
  tabline = false,
  clear_done_on_focus = true,
  notify = true,
  remind_after = 120,
  stale_minutes = 30,
  poll_ms = 2000,
  label = "branch",
}

---@type AgentStatusConfig
M.options = vim.deepcopy(M.defaults)

function M.set(opts)
  M.options = vim.tbl_deep_extend("force", vim.deepcopy(M.defaults), opts or {})
end

return M
