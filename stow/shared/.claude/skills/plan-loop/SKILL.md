---
name: plan-loop
description:
  Plan work with the user in a PLAN.md, then implement it step by step, with
  /clear once the context fills up. Use before creating a plan, when the user
  mentions a PLAN.md, or when resuming work after /clear.
user-invocable: true
disable-model-invocation: false
---

# Plan loop

We discuss the work, write it down in a plan note, then implement it step by
step, with `/clear` once the context fills up. This keeps the context small:
cheaper, and you stay sharper.

Check your section under [Agents](#agents) for the recommended model, context
metering, and worktree specifics.

## Gather information

Work back and forth with me, starting with your open questions and outline
before writing the plan.

## Plan note and PLAN.md

When I mention a PLAN.md, ask whether to use a git worktree or work directly.

Keep the plan details in a plan note, stored where my instructions say, and
reference it from the repo's `PLAN.md`. The note is the source of truth that
survives `/clear`:

- Goal, decisions made (with a short why, including rejected alternatives when
  non-obvious), open questions.
- Steps as a checklist.
- Tests (mapping each test to the specific break only it catches) and
  Verification (what to run outside unit tests to confirm the change works),
  when applicable.
- Key files to re-read when resuming.

Update it as soon as a decision is made, not only after a step.

`PLAN.md` at the root of the worktree, or at the repo root when working
directly, only indexes the active plans: a heading per plan, then
`See @/absolute/path/to/note.md`.

## Step loop

Keep the context under the limit: 200k tokens or 20% of the window, whichever
comes first, and never past 25% (250k tokens when the window size is not
reported).

1. After `/clear`, read `PLAN.md` before doing anything else, and ask which
   plan if it lists several. Then read that plan note and the notes and files
   it links or lists. If no `PLAN.md` is at the root of the current checkout,
   check active worktrees and ask which one.
2. Check context usage (see [Agents](#agents)) and estimate what the first
   unticked step will add. If that would take the context well past the limit,
   stop and ask me to run `/clear`, then `/plan-loop`; if the step alone would,
   propose splitting it. Otherwise execute the step using `implement-step`
   (you may skip its blind review pass on trivial, mechanical steps unless the
   step ran past the context limit).
3. Update the plan note: tick the step once its commits land, record decisions
   and findings, name the next step.
4. Re-read all of the plan note for contradictory or outdated passages and fix
   them.
5. If the step or the re-read raised a decision, a surprise or a change of
   course, discuss it with me. Otherwise continue with the next step (back to
   2).

When a `Context window: ...` warning arrives:

- If the rest of the step and steps 3–4 fit under 25%, finish them, and add an
  unticked item to the plan note ahead of the next step: `/self-review` the
  step, since it ran past the limit.
- Otherwise pause: leave the work uncommitted, and record in the plan note
  where you are in the step and what is left of it.

Then stop and ask me to run `/clear`, then `/plan-loop`.

Only the frontmatter's `status` says whether a plan is finished: `active` while
it is worked on, `done` once finished, `canceled` when abandoned. Unticked
steps do not keep a plan active.

When every step is ticked, set `status: done`. I may also finish a plan with
steps left: they stay unticked, and it is `done` all the same. When I abandon
it, set `status: canceled`. Either way, drop its entry from `PLAN.md`. Ask
whether to delete `PLAN.md` if it lists no other plan and, if used, the
worktree. First check its branch is in the main branch
(`git merge-base --is-ancestor HEAD main`), then remove the worktree and branch
(see [Agents](#agents)).

## Agents

### Claude

- **Model:** Opus at high effort. If you are not running on Opus, say so and
  ask whether to proceed anyway. You cannot see the effort level (no need to
  remind me about it).
- **Context usage:** the `context-meter` plugin
  (`~/.claude/local-plugins/context-meter`) reports usage on demand through
  `mcp__context-meter__usage` (load it with ToolSearch), and adds a
  `Context window: ...` warning to a tool result once the context passes the
  limit.
- **Worktrees:** live under `.claude/worktrees/<tree-name>/` (check
  `.claude/worktrees/*/PLAN.md` when resuming from the main checkout). To clean
  up from a session inside the worktree, call `ExitWorktree` with `remove` — it
  counts commits against the session's starting point, not the main branch, so
  once the branch is merged and I agreed, pass `discard_changes: true`. From
  the main checkout, run `git worktree remove <path>`, then
  `git branch -d <branch>` (the worktree removal keeps the branch).

### Antigravity/Gemini

- **Model:** Gemini Neon at high effort. If you are not running on Gemini Neon,
  say so and ask whether to proceed anyway. You cannot see the effort level (no
  need to remind me about it).

- **Context usage:** the `context-meter` plugin
  (`~/.gemini/config/plugins/context-meter`) injects a `Context window: ...`
  system message once the context passes 200k tokens. Check usage on demand
  from the session transcript (readable inside the sandbox):

  ```bash
  t="$ANTIGRAVITY_APP_DATA_DIR/brain/$ANTIGRAVITY_CONVERSATION_ID"
  jq -rs '
    [.[] | select(.type == "PLANNER_RESPONSE")] | last |
    if . then
      ((.input_tokens // 0) + (.cache_read_tokens // 0)) as $n |
      "\(($n / 1000) | round)k tokens (\(.model // "unknown"))"
    else "not measured yet" end
  ' "$t/.system_generated/logs/transcript.jsonl"
  ```

- **Worktrees:** use standard `git worktree add`, `git worktree list` (to find
  an active worktree's `PLAN.md`), and `git worktree remove <path>` followed by
  `git branch -d <branch>`.

### Vibe

- **Model:** Mistral 5 Flash at max effort. Check which model is active; if
  it is not Mistral 5 Flash (`mistral-5-0-flash`), say so and ask whether to
  proceed anyway. You cannot see the effort level (no need to remind me about
  it):

  ```bash
  sid=$(jq -r .session_id ~/.vibe/logs/session/active/*.lock.json)
  jq -r .config.active_model ~/.vibe/logs/session/unified/$sid/meta.json
  ```

- **Context usage:** the context-meter plugin
  (`~/.vibe/plugins/context-meter`) pushes a `Context window: ...` warning
  into a tool result once usage passes 200k tokens, once per session; when it
  arrives, follow the warning instructions above. On-demand fallback (same
  `$sid` as above) — the plugin's state file holds the real token counts:

  ```bash
  find ~/.vibe/plugin-data -path "*context-meter/$sid.json" -exec cat {} +
  ```

  `input_tokens` + `output_tokens` is the usage, `warned` whether the warning
  already fired. (`context-breakdown.json` next to `meta.json` holds
  character counts, not tokens; do not sum it as tokens.) Vibe also
  auto-compacts at 400k tokens (`auto_compact_threshold`), independently of
  this skill's lower limit.

- **Worktrees:** use standard `git worktree add`, `git worktree list` (to find
  an active worktree's `PLAN.md`), and `git worktree remove <path>` followed by
  `git branch -d <branch>`.
