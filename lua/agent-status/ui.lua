-- The tabline, the statusline part and the highlight groups.
local config = require("agent-status.config")
local sessions = require("agent-status.sessions")

local M = {}

local groups = { busy = "Busy", waiting = "Waiting", done = "Done" }
local links = { busy = "DiagnosticWarn", waiting = "DiagnosticError", done = "DiagnosticHint" }

function M.highlights()
  local tab = vim.api.nvim_get_hl(0, { name = "TabLine", link = false })
  local sel = vim.api.nvim_get_hl(0, { name = "TabLineSel", link = false })
  for state, name in pairs(groups) do
    vim.api.nvim_set_hl(0, "AgentStatus" .. name, { link = links[state], default = true })
    local fg = vim.api.nvim_get_hl(0, { name = "AgentStatus" .. name, link = false }).fg
    vim.api.nvim_set_hl(0, "AgentStatusTab" .. name, { fg = fg, bg = tab.bg, bold = true })
    vim.api.nvim_set_hl(0, "AgentStatusTab" .. name .. "Sel", { fg = fg, bg = sel.bg, bold = true })
  end
end

local priority = { waiting = 3, busy = 2, done = 1 }

-- The most urgent state among the sessions shown in a tab, and the label of the first one.
local function tab_state(tabpage)
  local best, label
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(tabpage)) do
    local s = sessions.for_buf(vim.api.nvim_win_get_buf(win))
    if s then
      label = label or s.label
      if priority[s.state] and (not best or priority[s.state] > priority[best]) then
        best = s.state
      end
    end
  end
  return best, label
end

local function buf_name(tabpage)
  local buf = vim.api.nvim_win_get_buf(vim.api.nvim_tabpage_get_win(tabpage))
  local name = vim.api.nvim_buf_get_name(buf)
  if name == "" then
    return "[No Name]"
  end
  local cmd = name:match("^term://.-//%d+:(.*)")
  return vim.fn.fnamemodify(cmd or name, ":t")
end

local function escape(text)
  return (text:gsub("%%", "%%%%"))
end

--- A complete tabline: tab number, state, and the session label or the buffer name.
function M.tabline()
  local parts = {}
  local current = vim.api.nvim_get_current_tabpage()
  local icons = config.options.icons
  for i, tabpage in ipairs(vim.api.nvim_list_tabpages()) do
    local is_current = tabpage == current
    local state, label = tab_state(tabpage)
    local hl = is_current and "TabLineSel" or "TabLine"
    local icon = ""
    if state then
      hl = "AgentStatusTab" .. groups[state] .. (is_current and "Sel" or "")
      icon = icons[state] .. " "
    end
    parts[#parts + 1] = string.format("%%%dT%%#%s# %d %s%s ", i, hl, i, escape(icon), escape(label or buf_name(tabpage)))
  end
  return table.concat(parts) .. "%#TabLineFill#%T"
end

---@return { waiting: integer, busy: integer, done: integer }
function M.counts()
  local c = { waiting = 0, busy = 0, done = 0 }
  for _, s in ipairs(sessions.list) do
    if c[s.state] then
      c[s.state] = c[s.state] + 1
    end
  end
  return c
end

--- A short summary for a statusline, such as "! 1  * 2". Empty when no session needs a look.
---@param opts? { highlight?: boolean }
function M.statusline(opts)
  local highlight = not opts or opts.highlight ~= false
  local c = M.counts()
  local icons = config.options.icons
  local parts = {}
  for _, state in ipairs({ "waiting", "busy", "done" }) do
    if c[state] > 0 then
      local text = escape(icons[state]) .. " " .. c[state]
      parts[#parts + 1] = highlight and ("%#AgentStatus" .. groups[state] .. "#" .. text .. "%*") or text
    end
  end
  return table.concat(parts, "  ")
end

return M
