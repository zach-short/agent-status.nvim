if vim.g.loaded_agent_status then
  return
end
vim.g.loaded_agent_status = true

vim.api.nvim_create_user_command("AgentStatus", function()
  require("agent-status").pick()
end, { desc = "Pick a Claude Code session" })

vim.api.nvim_create_user_command("AgentStatusNext", function()
  require("agent-status").next()
end, { desc = "Go to the next Claude Code session that waits for you" })
