local M = {}

local cache = vim.env.XDG_CACHE_HOME or vim.fs.joinpath(vim.env.HOME or "", ".cache")

---@class AgentStatusConfig
M.defaults = {
  -- Where the Claude Code hooks write one JSON file for each session. The hooks read
  -- AGENT_STATUS_DIR, so set both when you move it.
  dir = vim.env.AGENT_STATUS_DIR or vim.fs.joinpath(cache, "agent-status"),
  -- Text shown for each state. Plain text by default because emoji widths differ by terminal.
  icons = { busy = "*", waiting = "!", done = "ok" },
  -- Set the tabline to require("agent-status").tabline(). Off: call it from your own tabline.
  tabline = false,
  -- Seeing a finished session's terminal clears its "done" state.
  clear_done_on_focus = true,
  -- Notify when a session starts to wait, and once more if it still waits after this many
  -- seconds (0 turns the reminder off).
  notify = true,
  remind_after = 120,
  -- A session whose Claude process is unknown drops out after this many minutes with no event.
  stale_minutes = 30,
  -- The folder is watched for changes; this poll is the backup and the check for dead sessions.
  poll_ms = 2000,
  -- "branch": repository and branch from the session's folder. "topic": the Haiku tag from the
  -- optional topic hook, with the branch label when there is no tag.
  label = "branch",
}

---@type AgentStatusConfig
M.options = vim.deepcopy(M.defaults)

function M.set(opts)
  M.options = vim.tbl_deep_extend("force", vim.deepcopy(M.defaults), opts or {})
end

return M
