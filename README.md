# agent-status.nvim

See the state of every Claude Code session from Neovim. Each session reports when it is busy, when it waits for you, and when it is done. The plugin shows that in your tabline or statusline, tells you when a session starts to wait, and takes you to it with one key.

It is made for running several Claude Code sessions at once in Neovim terminals, for example one for each git worktree.

## What it does

- Colours each tab by the most urgent session in it: waiting, then busy, then done.
- Labels a session with its repository and branch, so `api · fix-login` and `api · new-billing` are easy to tell apart.
- `:AgentStatusNext` goes to the session that has waited longest. Run it again for the next one.
- `:AgentStatus` lists every session, waiting ones first, and opens the one you pick. Sessions outside this Neovim (in tmux or another terminal) are listed too.
- Sends a notification when a session starts to wait, and one reminder if it still waits two minutes later. No notification is sent for the session on your screen.
- Opening a finished session's terminal clears its "done" state.

## How it works

Claude Code runs a small shell script on its hook events. The script writes one JSON file for each session to `~/.cache/agent-status/`, with the state, the folder, and the chain of parent process ids. The plugin watches that folder. It links a session to a terminal buffer when the buffer's job is one of those parent processes, and it drops a session whose Claude process has exited.

The script runs on every tool call, so it stays cheap: no `jq`, no git, and the process walk happens once for each session. Git runs in Neovim, in the background, for the labels.

## Install

Two parts: the Neovim plugin, and the Claude Code hooks that feed it. Neovim 0.10 or later.

### Neovim

With [lazy.nvim](https://github.com/folke/lazy.nvim):

```lua
{
  "zach-short/agent-status.nvim",
  event = "VeryLazy",
  opts = { tabline = true },
  keys = {
    { "<leader>aa", "<cmd>AgentStatus<cr>", desc = "Claude sessions" },
    { "<leader>an", "<cmd>AgentStatusNext<cr>", desc = "Next waiting session" },
  },
}
```

### Claude Code

The repository is also a Claude Code plugin that carries the hooks. In Claude Code:

```
/plugin marketplace add zach-short/agent-status.nvim
/plugin install agent-status@agent-status
```

Then start `claude` in a Neovim terminal and run `:checkhealth agent-status`.

## Configuration

These are the defaults.

```lua
require("agent-status").setup({
  dir = "~/.cache/agent-status", -- also read by the hooks from AGENT_STATUS_DIR
  icons = { busy = "*", waiting = "!", done = "ok" },
  tabline = false, -- true sets the whole tabline
  clear_done_on_focus = true,
  notify = true,
  remind_after = 120, -- seconds; 0 turns the reminder off
  stale_minutes = 30,
  poll_ms = 2000,
  label = "branch", -- or "topic"
})
```

The colours link to `DiagnosticWarn`, `DiagnosticError` and `DiagnosticHint`, so they follow your colour scheme. Change `AgentStatusBusy`, `AgentStatusWaiting` and `AgentStatusDone` to set your own.

### Your own tabline or statusline

`require("agent-status").tabline()` returns a full tabline. `require("agent-status").statusline()` returns a short summary such as `! 1  * 2`, and `counts()` returns the numbers. For lualine:

```lua
sections = {
  lualine_x = {
    function() return require("agent-status").statusline({ highlight = false }) end,
  },
}
```

The `User AgentStatusChanged` autocommand fires after each change.

### Topic labels

`label = "topic"` shows a two or three word topic for each session in place of the branch. The topic comes from one Haiku call for each prompt you send, so it is off by default. To turn it on, set `AGENT_STATUS_TOPICS=1` in the environment Claude Code starts in. It needs `jq`.

## Limits

- A session started in tmux inside a Neovim terminal is listed, but it is not linked to the terminal, because the tmux server is not a child of Neovim.
- The states come from Claude Code's hook events (`UserPromptSubmit`, `PreToolUse`, `Notification`, `Stop`, `SessionEnd`). "Waiting" covers both a permission prompt and an idle prompt.
- Tested on macOS with Neovim 0.12 and Claude Code 2.x. The script uses only POSIX shell tools.

## Tests

```sh
nvim --headless -u NONE -i NONE --cmd "set rtp+=." -l tests/run.lua
```

The tests use fake session files and real terminal buffers, and one test runs the hook script inside a Neovim terminal.

## Licence

MIT
