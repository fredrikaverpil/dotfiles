-- Picks each plugin's target revision from the data `plan` fetched, writes
-- RUN/plan.json and prints a summary. Run by `plan` under `nvim --clean -l`,
-- for vim.version, which vim.pack uses to match tags against a range.
--
-- Usage: nvim --clean -l plan.lua RUN NAME...

local run = arg[1]
local names = vim.list_slice(arg, 2)

local function read(path)
  local f = io.open(path)
  if not f then
    return nil
  end
  local s = f:read("*a")
  f:close()
  return s
end

local function exists(path)
  return vim.uv.fs_stat(path) ~= nil
end

local function decode(s)
  return vim.json.decode(s, { luanil = { object = true, array = true } })
end

local function jsonl(path)
  local out = {}
  for l in vim.gsplit(read(path) or "", "\n", { trimempty = true }) do
    table.insert(out, decode(l))
  end
  return out
end

local function short(rev)
  return rev and rev:sub(1, 8) or "?"
end

local function git(dir, ...)
  local r = vim.system({ "git", "-C", dir, ... }, { text = true }):wait()
  if r.code ~= 0 then
    return nil
  end
  return vim.trim(r.stdout)
end

local function is_ancestor(dir, a, b)
  return vim.system({ "git", "-C", dir, "merge-base", "--is-ancestor", a, b }):wait().code == 0
end

local function has_commit(dir, rev)
  return rev and git(dir, "cat-file", "-e", rev .. "^{commit}") ~= nil
end

local lock = decode(read(run .. "/lock.json")).plugins
local plan = {}

for _, name in ipairs(names) do
  local l = lock[name]
  local p = { name = name, src = l.src, version = l.version, old = l.rev, flags = {}, notes = {} }
  table.insert(plan, p)
  local meta = run .. "/meta/" .. name
  local dir = run .. "/repos/" .. name .. ".git"
  local err = read(meta .. "/error")
  if err then
    p.status = "error"
    p.error = vim.trim(err)
    goto continue
  end

  do
    local forge = l.src:match("^https://github%.com/") and "github"
      or l.src:match("^https://codeberg%.org/") and "codeberg"
      or "other"
    p.forge = forge
    p.in_config = exists(meta .. "/in_config")
    local repo = decode(read(meta .. "/repo.json") or "null")
    if repo then
      local path = l.src:gsub("^https://[^/]+/", ""):gsub("%.git$", ""):gsub("/$", "")
      if repo.full_name and repo.full_name:lower() ~= path:lower() then
        table.insert(p.flags, ("repo moved: %s → %s"):format(path, repo.full_name))
      end
      if repo.archived then
        table.insert(p.notes, "archived")
      end
    elseif forge ~= "other" then
      table.insert(p.notes, "no forge metadata (" .. meta .. "/forge.log)")
    end
    if not has_commit(dir, l.rev) then
      table.insert(p.flags, "locked rev " .. short(l.rev) .. " is gone from the remote (history rewritten)")
    end

    local remote_head = vim.trim(read(meta .. "/remote_head") or "")
    local v = l.version
    if v == nil or v:match("^'.*'$") then
      local name_v = v and v:sub(2, -2)
      local branch = name_v or remote_head
      local is_branch = git(dir, "show-ref", "--verify", "--quiet", "refs/heads/" .. branch) ~= nil
      if not is_branch then
        -- A pinned tag or commit.
        p.kind = "pinned"
        local rev = git(dir, "rev-parse", branch .. "^{commit}")
        p.target = l.rev
        if rev and rev ~= l.rev then
          table.insert(p.flags, ("pinned %s now points to %s, lock has %s"):format(branch, short(rev), short(l.rev)))
        end
        p.status = "pinned"
        goto continue
      end
      p.kind = "branch"
      p.branch = branch
      local installed = vim.trim(read(meta .. "/installed_branch") or "")
      if not name_v and installed ~= "" and installed ~= branch then
        table.insert(
          p.flags,
          ("default branch changed: installed copy tracks %s, remote default is %s"):format(installed, branch)
        )
      end
      local head = git(dir, "rev-parse", "refs/heads/" .. branch)
      p.target = head
      for _, e in ipairs(jsonl(meta .. "/activity.jsonl")) do
        if e.type == "force_push" then
          table.insert(p.flags, ("force push on %s %s by %s"):format(branch, e.ts:sub(6, 10), e.actor or "?"))
        end
      end
    else
      p.kind = "range"
      local range = vim.version.range(v)
      local default = remote_head
      local tags = {}
      for tag in vim.gsplit(git(dir, "tag", "--list") or "", "\n", { trimempty = true }) do
        local ver = vim.version.parse(tag, { strict = true })
        if ver and range and range:has(ver) then
          table.insert(tags, { tag = tag, ver = ver })
        end
      end
      table.sort(tags, function(a, b)
        return a.ver > b.ver
      end)
      if #tags == 0 then
        p.status = "error"
        p.error = "no tag fits " .. v
        goto continue
      end
      p.target_tag = tags[1].tag
      p.target = git(dir, "rev-parse", p.target_tag .. "^{commit}")
      p.old_tag = (git(dir, "tag", "--points-at", l.rev) or ""):match("^[^\n]*")
      if
        not is_ancestor(dir, p.target, "refs/heads/" .. default)
        and (git(dir, "branch", "--contains", p.target) or "") == ""
      then
        table.insert(p.flags, ("tag %s points to %s, on no branch"):format(p.target_tag, short(p.target)))
      end
    end

    -- Status against the locked revision.
    if p.target == l.rev then
      p.status = "unchanged"
    elseif not has_commit(dir, l.rev) then
      p.status = "update"
    elseif is_ancestor(dir, l.rev, p.target) then
      p.status = "update"
    elseif is_ancestor(dir, p.target, l.rev) then
      p.newest = p.target_tag or short(p.target)
      p.target = l.rev
      p.status = "ahead"
    else
      p.status = "update"
      table.insert(p.flags, "locked rev is not an ancestor of the target (history rewritten)")
    end
    -- The host can run other revisions than the lockfile's: an update not
    -- committed, or a lockfile pulled from another host.
    local installed = vim.trim(read(meta .. "/installed_rev") or "")
    if installed ~= "" and installed ~= l.rev then
      p.installed = installed
      local function count(a, b)
        return tonumber(git(dir, "rev-list", "--count", a .. ".." .. b))
      end
      if not has_commit(dir, installed) then
        p.installed_is = "gone from the remote"
      elseif installed == p.target then
        p.installed_is = "at the target"
      elseif is_ancestor(dir, p.target, installed) then
        p.installed_is = ("%d commits past the target"):format(count(p.target, installed))
      elseif is_ancestor(dir, installed, l.rev) then
        p.installed_is = ("%d commits behind the lockfile"):format(count(installed, l.rev))
      elseif is_ancestor(dir, l.rev, installed) then
        p.installed_is = ("%d commits past the lockfile, short of the target"):format(count(l.rev, installed))
      else
        p.installed_is = "diverged from the lockfile"
      end
    end
    if p.status == "update" then
      p.commits = tonumber(git(dir, "rev-list", "--count", l.rev .. ".." .. p.target))
    end
  end
  ::continue::
end

local f = assert(io.open(run .. "/plan.json", "w"))
f:write(vim.json.encode(plan, { indent = "  " }), "\n")
f:close()

-- Summary.
local by = { update = {}, ahead = {}, unchanged = {}, pinned = {}, error = {} }
for _, p in ipairs(plan) do
  table.insert(by[p.status], p)
end
local function range_str(p)
  if p.kind == "range" then
    return ("%s..%s"):format(p.old_tag ~= "" and p.old_tag or short(p.old), p.target_tag or short(p.target))
  end
  return ("%s..%s"):format(short(p.old), short(p.target))
end
local out = {}
local function say(fmt, ...)
  table.insert(out, fmt:format(...))
end
if #by.update > 0 then
  say("update (%d):", #by.update)
  for _, p in ipairs(by.update) do
    say("  %s %s: %d commits", p.name, range_str(p), p.commits or 0)
  end
end
for _, p in ipairs(by.ahead) do
  say("ahead: %s: locked %s is past the newest, %s; left as is", p.name, short(p.old), p.newest)
end
if #by.unchanged > 0 then
  say("unchanged: %d", #by.unchanged)
end
for _, p in ipairs(by.pinned) do
  say("pinned: %s at %s", p.name, short(p.old))
end
for _, p in ipairs(by.error) do
  say("error: %s: %s", p.name, p.error)
end
local flagged = false
for _, p in ipairs(plan) do
  for _, fl in ipairs(p.flags) do
    if not flagged then
      say("flags:")
      flagged = true
    end
    say("  %s: %s", p.name, fl)
  end
end
for _, p in ipairs(plan) do
  if #p.notes > 0 then
    say("note: %s: %s", p.name, table.concat(vim.fn.uniq(vim.fn.sort(p.notes)), "; "))
  end
end
local first = true
for _, p in ipairs(plan) do
  if p.installed then
    if first then
      say("installed copy differs from the lockfile:")
      first = false
    end
    say("  %s: %s, %s", p.name, short(p.installed), p.installed_is)
  end
end
local stale = {}
for _, p in ipairs(plan) do
  if p.in_config == false then
    table.insert(stale, p.name)
  end
end
if #stale > 0 then
  say("not in config: %s", table.concat(stale, " "))
end
io.write(table.concat(out, "\n"), "\n")
