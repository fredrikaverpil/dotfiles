---
name: second-opinion
description: >-
  Ask another model/harness (Claude via `claude`, Gemini via `agy`, or Mistral
  via `vibe`) for a second opinion on a plan, design, diff or question, and
  carry follow-up turns in the same session. Use when the user asks for a
  second opinion, names another model/harness, or when an independent review
  from a different model would help.
user-invocable: true
allowed-tools: Bash(~/.claude/skills/second-opinion/scripts/ask *)
---

# Second Opinion

`~/.claude/skills/second-opinion/scripts/ask` sends one turn to `claude`,
`agy`, or `vibe` and prints `harness: <name>`, `session_id: <id>`,
`resume: <cmd>`, a blank line, then the model's reply. A `status:` line means
the turn failed or timed out; a `denied:` line names tools that were refused.

```sh
~/.claude/skills/second-opinion/scripts/ask <claude|agy|vibe> \
  [-r ID] [-m MODEL] [-e EFFORT] [--add-dir DIR]... \
  [-t SECONDS] [--allow-edits] [PROMPT]
```

- The prompt is the last argument (after `--` when it starts with `-`), or
  stdin (a quoted heredoc for long ones).
- `-m`: override the harness's default model.
- `-e`: reasoning/thinking effort (`low`, `medium`, `high`, `xhigh`, `max`;
  `vibe` also accepts `off`, `agy` accepts `none`).
- `-t`: time limit for the call in seconds, default `540`.

## Choosing a harness and model

If the user did not specify which harness or model to consult, ask them before
calling `ask` — offering these defaults (and the option to consult more than
one in parallel). When the user names a different model or effort level, pass
it via `-m MODEL` and `-e EFFORT` (`ask` translates these to each CLI's flags:
`claude --model`/`--effort`, `agy --model`/`--effort`, and
`vibe --model`/`--thinking`):

| Harness  | Default model              | Notable `-m` values                                                       | Resume command       |
| -------- | -------------------------- | ------------------------------------------------------------------------- | -------------------- |
| `claude` | `opus`                     | `opus`, `sonnet`, `fable`, or full model name                             | `claude -r <id>`     |
| `agy`    | `gemini-4-neon-high`       | `gemini-4-neon-xhigh`, `gemini-4-carbon-high`, `gemini-helium-high`, etc. | `agy -r <id>`        |
| `vibe`   | Vibe default (`mistral-5-0-flash`) | `mistral-large-4-0`, `mistral-5-0-flash`, `mistral-5-0-nano`, etc. | `vibe --resume <id>` |

- The `vibe` default is not pinned in `ask` (unlike `claude` and `agy`): new
  sessions follow `active_model` in `~/.vibe/config.toml`, or Vibe's own
  default when unset. Read that file to name the model when offering
  defaults.
- To check exact model IDs if unsure: run `agy models` for `agy`; for `vibe`
  or `agy`, an unknown model name also prints the list of available models.
- Omitting `-e` uses each harness's default/configured effort (for `claude`,
  `settings.json`; for `vibe`, the model's default thinking level — some Vibe
  models fix thinking level and reject overrides).
- For `vibe`, `-m` and `-e` apply to new sessions only; on `-r` follow-ups,
  Vibe keeps the session's original model and thinking level.

## Asking

- Invoke the `ask` script using its literal expanded path (e.g.
  `/home/fredrik/.claude/skills/second-opinion/scripts/ask` rather than
  `~/.claude/...`) and as a standalone command without `&&` or `$(...)` so
  prefix-based command approvals continue to match.
- Run from the current directory, without `cd`: the consulted model works in it,
  can read repo files, run verification commands (e.g. `git diff`, tests), and
  search the web. Point it at files instead of pasting their contents.
- Content not on disk goes in a scratch file passed with `--add-dir <dir>`, as
  does any directory outside the current one.
- Write a self-contained prompt: the other model has none of this conversation.
  Say what to look at, what the change is for, and what kind of answer you want.
- Never send secrets (`.env` files, tokens, credentials).
- Each harness runs in non-blocking autonomous mode so headless runs do not
  hang on prompts (existing deny rules still apply). On a new session, `ask`
  prepends an instruction not to modify repository files; pass `--allow-edits`
  only if the user explicitly asks that model to change files. Afterwards,
  check `git status` if files could have been touched (and show `git diff` when
  edits were requested).
- Set a generous command timeout (600s) and run long reviews or multi-harness
  panels in parallel / in the background.

## Follow-ups

- Keep the `(harness, session_id)` pair for each topic. A follow-up on the same
  topic goes to that harness with `-r <id>` (and the same `--add-dir` flags if
  needed); a new topic starts a new session.
- Pass the user's follow-up on as they put it, plus any context the other model
  lacks.
- Give the user the `resume:` command so they can continue the session
  interactively themselves.

## Reporting

Show each model's reply as it is, not paraphrased, under a heading naming the
harness/model, session id, and interactive resume command. Where you disagree
or know better, say so after it, as your own view.
