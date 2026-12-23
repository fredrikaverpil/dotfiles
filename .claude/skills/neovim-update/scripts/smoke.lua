-- Sourced by `smoke` with -c, before VimEnter. SMOKE_PHASE is sync (check out
-- the lockfile's revisions and wait for the PackChanged hooks) or check (open
-- files). Errors and warnings go to SMOKE_OUT/<phase>.errors.

local phase, out = vim.env.SMOKE_PHASE, vim.env.SMOKE_OUT
local errors = {}

local function note(msg)
  for l in vim.gsplit(tostring(msg), "\n", { trimempty = true }) do
    table.insert(errors, l)
  end
end

local function children()
  return vim.api.nvim_get_proc_children(vim.fn.getpid())
end

local function finish()
  for l in vim.gsplit(vim.fn.execute("messages"), "\n", { trimempty = true }) do
    if l:match("^E%d+:") or l:match("[Ee]rror") or l:match("[Ww]arn") then
      note("message: " .. l)
    end
  end
  -- The config routes vim.notify to the snacks notifier.
  local ok, history = pcall(function()
    return Snacks.notifier.get_history()
  end)
  if ok and type(history) == "table" then
    for _, n in ipairs(history) do
      local level = tostring(n.level or ""):lower()
      if level == "error" or level == "warn" then
        note(("notify %s: %s"):format(level, n.msg))
      end
    end
  end
  vim.fn.writefile(errors, out .. "/" .. phase .. ".errors")
  vim.cmd("qall!")
end

local function sync()
  local ok, err = pcall(vim.pack.update, nil, { target = "lockfile", force = true })
  if not ok then
    note("vim.pack.update: " .. tostring(err))
  end
  -- Hooks start builds and installs as child processes, some scheduled.
  vim.wait(2000)
  if not vim.wait(600000, function()
    return #children() == 0
  end, 500) then
    local cmds = {}
    for _, pid in ipairs(children()) do
      table.insert(cmds, vim.trim(vim.fn.system({ "ps", "-o", "args=", "-p", tostring(pid) })))
    end
    vim.fn.writefile(cmds, out .. "/children")
  end
  local lock = vim.json.decode(table.concat(vim.fn.readfile(vim.o.packlockfile), "\n")).plugins
  local mismatch = {}
  for _, p in ipairs(vim.pack.get(nil, { info = false })) do
    local want = lock[p.spec.name] and lock[p.spec.name].rev
    if want and p.rev ~= want then
      table.insert(mismatch, ("%s at %s, lockfile %s"):format(p.spec.name, p.rev:sub(1, 8), want:sub(1, 8)))
    end
  end
  vim.fn.writefile(mismatch, out .. "/mismatch")
  finish()
end

local function check()
  local config = vim.fn.stdpath("config")
  for _, f in ipairs({ config .. "/init.lua", config .. "/README.md" }) do
    local ok, err = pcall(vim.cmd.edit, f)
    if not ok then
      note(("edit %s: %s"):format(f, err))
    end
    vim.wait(3000)
  end
  finish()
end

vim.api.nvim_create_autocmd("VimEnter", {
  once = true,
  callback = function()
    -- After the config's own VimEnter work, which it schedules.
    vim.defer_fn(phase == "sync" and sync or check, 3000)
  end,
})
