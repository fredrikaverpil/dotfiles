require("lazyload").on_vim_enter(function()
  vim.pack.add({
    { src = "https://github.com/folke/sidekick.nvim", version = vim.version.range("*") },
  })

  require("sidekick").setup({
    cli = {
      win = {
        split = {
          width = 120,
        },
      },
      ---@type table<string, sidekick.cli.Config|{}>
      tools = {
        amp = { cmd = { "amp", "threads", "continue" } },
        antigravity = { cmd = { "agy", "--continue" } },
        codex = { cmd = { "codex", "resume", "--last" } },
        opencode = { cmd = { "opencode", "--continue" } },
        pi = { cmd = { "pi", "--continue" } },
        omp = { cmd = { "omp", "--resume" } },
        vibe = { cmd = { "vibe", "--continue" } },

        claude = {
          cmd = {
            "claude",
            "--continue",
            "--allowedTools=Bash(gh:*)",
            "--allowedTools=RunBash(go:*)",
            "--allowedTools=Read(~/code/public/**)",
          },
        },

        ["pi via omlx"] = {
          cmd = { "omlx", "launch", "pi", "--continue" },
        },
      },
    },
  })

  -- Neovim can abort when a window option is set in a background tab.
  -- TODO: drop once https://github.com/neovim/neovim/issues/43432 is fixed.
  local terminal = require("sidekick.cli.terminal")
  local fix_cursorline = terminal.fix_cursorline
  function terminal:fix_cursorline()
    if self:win_valid() and vim.api.nvim_win_get_tabpage(self.win) == vim.api.nvim_get_current_tabpage() then
      fix_cursorline(self)
    end
  end

  -- Show one CLI window at a time.
  local open_win = terminal.open_win
  function terminal:open_win()
    for _, other in pairs(terminal.terminals) do
      if other ~= self then
        other:hide()
      end
    end
    open_win(self)
  end

  -- Keymaps
  local map = vim.keymap.set

  map({ "n", "t", "i", "x" }, "<c-.>", function()
    require("sidekick.cli").toggle()
  end, { desc = "Sidekick Toggle" })

  map("n", "<leader>aa", function()
    require("sidekick.cli").toggle()
  end, { desc = "Sidekick Toggle CLI" })

  map("n", "<leader>as", function()
    require("sidekick.cli").select()
  end, { desc = "Select CLI" })

  map("n", "<leader>ad", function()
    require("sidekick.cli").close()
  end, { desc = "Detach a CLI Session" })

  map({ "x", "n" }, "<leader>at", function()
    require("sidekick.cli").send({ msg = "{this}" })
  end, { desc = "Send This" })

  map("n", "<leader>af", function()
    require("sidekick.cli").send({ msg = "{file}" })
  end, { desc = "Send File" })

  map("x", "<leader>av", function()
    require("sidekick.cli").send({ msg = "{selection}" })
  end, { desc = "Send Visual Selection" })

  map({ "n", "x" }, "<leader>ap", function()
    require("sidekick.cli").prompt()
  end, { desc = "Sidekick Select Prompt" })
end)
