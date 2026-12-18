require("lazyload").on_vim_enter(function()
  vim.pack.add({
    { src = "https://github.com/obsidian-nvim/obsidian.nvim", version = vim.version.range("*") },
    { src = "https://github.com/folke/snacks.nvim", version = vim.version.range("*") }, -- sub-dependency
  })

  -- Vaults live in iCloud on macOS.
  local base = vim.fn.has("mac") == 1 and vim.fn.expand("~/Library/Mobile Documents/iCloud~md~obsidian/Documents")
    or vim.fn.expand("~/Documents/Obsidian")
  local vaults = {
    personal = { path = vim.fs.joinpath(base, "personal") },
    work = { path = vim.fs.joinpath(base, "work") },
  }

  ---@param title string
  local function date_prefixed_id(title)
    return os.date("%Y-%m-%d") .. "-" .. title
  end

  -- A note in a vault's Research/ gets its own folder for its material.
  local research_dirs = {}
  for _, vault in pairs(vaults) do
    research_dirs[vim.fs.joinpath(vault.path, "Research")] = true
  end

  ---@param spec { id: string, dir: obsidian.Path }
  local function note_path(spec)
    local id = tostring(spec.id)
    if research_dirs[vim.fs.normalize(tostring(spec.dir))] then
      return spec.dir / id / id
    end
    return spec.dir / id
  end

  require("obsidian").setup({
    workspaces = vim.tbl_values(vaults),

    picker = {
      name = "snacks.picker",
    },

    daily_notes = {
      folder = "Daily",
      template = "daily.md",
    },

    attachments = {
      folder = "./",
    },

    templates = {
      folder = "_templates",
      date_format = "%Y-%m-%d",
      time_format = "%H:%M",
      substitutions = {},
      customizations = {
        ["meeting_notes"] = {
          notes_subdir = "Meeting notes",
          note_id_func = date_prefixed_id,
        },
        ["research"] = {
          notes_subdir = "Research",
          note_id_func = date_prefixed_id,
        },
        ["plan"] = {
          notes_subdir = "Plans",
          note_id_func = date_prefixed_id,
        },
      },
    },

    note_id_func = date_prefixed_id,
    note_path_func = note_path,
    frontmatter = {
      enabled = true,
      sort = false,
      func = function(note)
        local frontmatter = note.frontmatter(note)
        frontmatter.id = note.id
        if frontmatter.tags == nil then
          frontmatter.tags = {}
        end
        if frontmatter.categories == nil then
          frontmatter.categories = {}
        end
        return frontmatter
      end,
    },

    ui = { enable = false },
    legacy_commands = false,
  })

  -- The vault follows the cwd: work notes when in work repos, personal elsewhere.
  -- Re-evaluated on every keymap so changing directory changes the vault.
  local function vault_for_cwd()
    local cwd = vim.fn.getcwd()
    -- Match any work org (they share a prefix) in public or private
    if cwd:match("/github%.com/einride[^/]*/") then
      return "work"
    else
      return "personal"
    end
  end

  -- A vault pinned via the switcher; nil means follow the cwd.
  local vault_override ---@type string?

  local function current_vault()
    return vault_override or vault_for_cwd()
  end

  -- Obsidian commands act on the *active* workspace, so align it with the cwd
  -- before running them; otherwise notes land in the wrong vault. The active
  -- workspace defaults to the first one (cwd rarely matches a vault path).
  -- Guarded to avoid obsidian's "Already in workspace" notification on every
  -- keypress.
  local function in_vault(action)
    local name = current_vault()
    ---@diagnostic disable-next-line: undefined-global
    if Obsidian.workspace.name ~= name then
      vim.cmd("Obsidian workspace " .. name)
    end
    action(vaults[name], name)
  end

  -- Keymaps
  vim.keymap.set("n", "<leader>nW", function()
    local choices = vim.tbl_keys(vaults)
    table.sort(choices)
    vim.ui.select(choices, {
      prompt = "Notes: vault",
      format_item = function(choice)
        return (current_vault() == choice and "* " or "  ") .. choice
      end,
    }, function(choice)
      if choice then
        vault_override = choice
      end
    end)
  end, { desc = "Notes: switch vault" })

  vim.keymap.set("n", "<leader>ns", function()
    in_vault(function(vault)
      ---@diagnostic disable-next-line: undefined-global
      Snacks.picker.grep({ dirs = { vault.path } })
    end)
  end, { desc = "Notes: search text" })

  vim.keymap.set("n", "<leader>nf", function()
    in_vault(function()
      vim.cmd("Obsidian quick_switch")
    end)
  end, { desc = "Notes: search filenames" })

  vim.keymap.set("n", "<leader>nn", function()
    in_vault(function()
      vim.cmd("Obsidian new")
    end)
  end, { desc = "Notes: new" })

  vim.keymap.set("n", "<leader>nd", function()
    in_vault(function()
      vim.cmd("Obsidian today")
    end)
  end, { desc = "Notes: daily note" })

  vim.keymap.set("n", "<leader>nt", function()
    in_vault(function()
      vim.cmd("Obsidian new_from_template")
    end)
  end, { desc = "Notes: new from template" })

  vim.keymap.set("n", "<leader>nS", function()
    in_vault(function(vault)
      vim.cmd.tabnew(vim.fs.joinpath(vault.path, "scratchpad.md"))
    end)
  end, { desc = "Notes: scratchpad" })

  vim.keymap.set("n", "<leader>no", function()
    in_vault(function(_, name)
      vim.ui.open("obsidian://open?vault=" .. name)
    end)
  end, { desc = "Notes: open Obsidian" })
end)
