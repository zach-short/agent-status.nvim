# agent-status.nvim

Track Claude Code sessions in Neovim terminals. Each tab shows whether a session needs input, is working or has finished. Repository and branch labels distinguish sessions in different worktrees.

- `:AgentStatusNext` jumps to the session waiting longest for input.
- `:AgentStatus` lists all sessions.

Requires Neovim 0.10 or later and Claude Code hooks.

[Installation and configuration](REFERENCE.md)
