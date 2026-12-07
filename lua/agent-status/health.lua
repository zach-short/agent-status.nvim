local M = {}

function M.check()
  local config = require("agent-status.config").options
  vim.health.start("agent-status.nvim")
  if vim.fn.has("nvim-0.10") == 1 then
    vim.health.ok("Neovim " .. tostring(vim.version()))
  else
    vim.health.error("Neovim 0.10 or later is required")
  end
  if vim.fn.isdirectory(config.dir) == 0 then
    vim.health.warn("No session folder yet: " .. config.dir, "Install the Claude Code hooks and start a session. See the README.")
    return
  end
  vim.health.ok("Session folder: " .. config.dir)
  local newest = 0
  for name, kind in vim.fs.dir(config.dir) do
    if kind == "file" and name:match("%.json$") then
      local stat = vim.uv.fs_stat(vim.fs.joinpath(config.dir, name))
      newest = math.max(newest, stat and stat.mtime.sec or 0)
    end
  end
  if newest == 0 then
    vim.health.info("No session has written its state yet. Start `claude` in a terminal and send a prompt.")
  else
    vim.health.ok(string.format("Last hook event %d seconds ago", os.time() - newest))
  end
  if vim.fn.executable("git") == 0 then
    vim.health.warn("git not found: labels fall back to the folder name")
  end
end

return M
