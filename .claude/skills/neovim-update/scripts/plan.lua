-- Picks each plugin's target revision from the data `plan` fetched, writes
-- RUN/plan.json and prints a summary. Run by `plan` under `nvim --clean -l`,
-- for vim.version, which vim.pack uses to match tags against a range.
--
-- Usage: nvim --clean -l plan.lua RUN CUTOFF LATEST NAME...

local run, cutoff, latest = arg[1], tonumber(arg[2]), arg[3] == "1"
local names = vim.list_slice(arg, 4)
local now = os.time()
local window = 30 * 86400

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

local function days_from_civil(y, m, d)
  y = m <= 2 and y - 1 or y
  local era = math.floor(y / 400)
  local yoe = y - era * 400
  local doy = math.floor((153 * ((m + 9) % 12) + 2) / 5) + d - 1
  return era * 146097 + yoe * 365 + math.floor(yoe / 4) - math.floor(yoe / 100) + doy - 719468
end

-- ISO 8601 (Z or ±HH:MM) to epoch seconds.
local function epoch(s)
  if not s then
    return nil
  end
  local y, mo, d, h, mi, se, rest = s:match("^(%d+)-(%d+)-(%d+)T(%d+):(%d+):(%d+)%.?%d*(.*)$")
  if not y then
    return nil
  end
  local t = days_from_civil(tonumber(y), tonumber(mo), tonumber(d)) * 86400 + h * 3600 + mi * 60 + se
  local sign, oh, om = rest:match("^([+-])(%d%d):?(%d%d)$")
  if sign then
    local off = tonumber(oh) * 3600 + tonumber(om) * 60
    t = sign == "+" and t - off or t + off
  end
  return t
end

local function day(t)
  return os.date("%m-%d", t)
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

local function commit_time(dir, rev)
  return tonumber(git(dir, "log", "-1", "--format=%ct", rev))
end

local security = vim.regex([[\c\v(secur|cve-|ghsa-|vulnerab|exploit|malicious|compromis|<rce>)]])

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
    local events = {}
    for _, e in ipairs(jsonl(meta .. "/activity.jsonl")) do
      e.t = epoch(e.ts)
      table.insert(events, e)
    end
    table.sort(events, function(a, b)
      return a.t > b.t
    end)
    -- GitHub's feed is complete for its 30 days; Codeberg's is not.
    local complete = forge == "github" and exists(meta .. "/activity.ok")

    -- branch_state BRANCH: the branch's revision at the cutoff, and its source.
    local function branch_state(branch, head)
      if latest then
        return head, "latest"
      end
      local oldest
      for _, e in ipairs(events) do
        if e.after and e.type ~= "tag_push" then
          if e.type == "force_push" then
            table.insert(p.flags, ("force push on %s %s by %s"):format(branch, day(e.t), e.actor or "?"))
          end
          oldest = e
        end
      end
      for _, e in ipairs(events) do
        if e.after and e.type ~= "tag_push" and e.t <= cutoff then
          if has_commit(dir, e.after) and is_ancestor(dir, e.after, head) then
            return e.after, "push " .. day(e.t)
          end
        end
      end
      if complete then
        if oldest and oldest.before and has_commit(dir, oldest.before) and oldest.t > cutoff then
          return oldest.before, "before push " .. day(oldest.t)
        end
        if not oldest then
          return head, "no push in 30 days"
        end
      end
      -- Commit dates: set by the author, so a backdated commit passes.
      table.insert(p.notes, "cooldown by commit date")
      for line in vim.gsplit(git(dir, "log", "--first-parent", "--format=%H %ct", head) or "", "\n") do
        local rev, ct = line:match("^(%x+) (%d+)$")
        if rev and tonumber(ct) <= cutoff then
          return rev, "commit " .. day(tonumber(ct))
        end
      end
      return nil, "no commit older than the cooldown"
    end

    -- push_time REV BRANCH: when REV reached BRANCH, by the forge's feed.
    local function push_time(rev, branch)
      local function contains(r)
        return r and has_commit(dir, r) and is_ancestor(dir, rev, r)
      end
      -- Oldest first: the push that brought REV, unless REV predates the feed.
      local pushes = vim.tbl_filter(function(e)
        return e.after and e.type ~= "tag_push"
      end, events)
      for i = #pushes, 1, -1 do
        local e = pushes[i]
        if contains(e.after) then
          local predates = e.before and contains(e.before) or (not e.before and i == #pushes)
          if not predates then
            return e.t, "push " .. day(e.t)
          end
          break
        end
      end
      if complete then
        local ct = commit_time(dir, rev)
        return math.min(ct, now - window), "pushed before " .. day(now - window)
      end
      local ct = commit_time(dir, rev)
      table.insert(p.notes, "tag time by commit date")
      return ct, "commit " .. day(ct)
    end

    local v = l.version
    if v == nil or v:match("^'.*'$") then
      local name_v = v and v:sub(2, -2)
      local branch = name_v or remote_head
      local is_branch = git(dir, "show-ref", "--verify", "--quiet", "refs/heads/" .. branch) ~= nil
      if not is_branch then
        -- A pinned tag or commit.
        p.kind = "pinned"
        local rev = git(dir, "rev-parse", branch .. "^{commit}")
        p.latest = rev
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
      p.latest = head
      p.target, p.source = branch_state(branch, head)
    else
      p.kind = "range"
      local range = vim.version.range(v)
      local default = remote_head
      local releases = {}
      for _, r in ipairs(jsonl(meta .. "/releases.jsonl")) do
        releases[r.tag] = r
      end
      local tag_pushes = {}
      for _, e in ipairs(events) do
        if e.type == "tag_push" then
          tag_pushes[e.tag] = e.t
        end
      end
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
      p.latest_tag = tags[1].tag
      p.latest = git(dir, "rev-parse", tags[1].tag .. "^{commit}")
      p.old_tag = (git(dir, "tag", "--points-at", l.rev) or ""):match("^[^\n]*")
      for _, t in ipairs(tags) do
        local rev = git(dir, "rev-parse", t.tag .. "^{commit}")
        local on_default = is_ancestor(dir, rev, "refs/heads/" .. default)
        if not on_default and (git(dir, "branch", "--contains", rev) or "") == "" then
          table.insert(p.flags, ("tag %s points to %s, on no branch"):format(t.tag, short(rev)))
        end
        local rel = releases[t.tag]
        local tt, src
        if rel and rel.ts then
          tt, src = epoch(rel.ts), "release " .. day(epoch(rel.ts))
          t.author = rel.author
        elseif tag_pushes[t.tag] then
          tt, src = tag_pushes[t.tag], "tag push " .. day(tag_pushes[t.tag])
        elseif on_default then
          tt, src = push_time(rev, default)
        else
          tt = commit_time(dir, rev)
          src = "commit " .. day(tt)
        end
        if latest or tt <= cutoff then
          p.target, p.target_tag, p.source = rev, t.tag, latest and "latest" or src
          break
        end
      end
      if not p.target then
        p.source = "no tag older than the cooldown"
      end
    end

    -- Status against the locked revision.
    if not p.target then
      p.target = l.rev
      p.status = "held"
    elseif p.target == l.rev then
      p.status = p.latest == l.rev and "unchanged" or "held"
    elseif not has_commit(dir, l.rev) then
      p.status = "update"
    elseif is_ancestor(dir, l.rev, p.target) then
      p.status = "update"
    elseif is_ancestor(dir, p.target, l.rev) then
      -- The lock is already past the cooldown's pick.
      p.target = l.rev
      p.status = p.latest == l.rev and "unchanged" or "held"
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
    if p.latest and p.latest ~= p.target and has_commit(dir, p.latest) then
      p.held_commits = tonumber(git(dir, "rev-list", "--count", p.target .. ".." .. p.latest))
      p.skipped = {}
      for line in vim.gsplit(git(dir, "log", "--format=%h %s", p.target .. ".." .. p.latest) or "", "\n") do
        if line ~= "" and security:match_str(line) then
          table.insert(p.skipped, line)
        end
      end
    end
  end
  ::continue::
end

local f = assert(io.open(run .. "/plan.json", "w"))
f:write(vim.json.encode(plan, { indent = "  " }), "\n")
f:close()

-- Summary.
local by = { update = {}, held = {}, unchanged = {}, pinned = {}, error = {} }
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
    say("  %s %s: %d commits, %s", p.name, range_str(p), p.commits or 0, p.source)
  end
end
if #by.held > 0 then
  say("held by cooldown (%d):", #by.held)
  for _, p in ipairs(by.held) do
    say("  %s: newest %s; stays at %s", p.name, p.latest_tag or short(p.latest), p.old_tag or short(p.old))
  end
end
for _, p in ipairs(plan) do
  if p.held_commits and p.held_commits > 0 and p.status == "update" then
    say("  %s: %d newer commits held back", p.name, p.held_commits)
  end
  for _, s in ipairs(p.skipped or {}) do
    say("  skipped: %s: %s", p.name, s)
  end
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
