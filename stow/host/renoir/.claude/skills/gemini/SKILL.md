---
name: gemini
description: Ask Gemini Helium, through the agy CLI, to review or answer something, and carry follow-up questions in the same Gemini conversation. Use when the user asks for Gemini, or when a second opinion from a different model would help, such as a review of a non-trivial plan, design or diff.
user-invocable: true
allowed-tools: Bash(~/.claude/skills/gemini/scripts/ask *)
---

# Gemini

`~/.claude/skills/gemini/scripts/ask` sends one turn to Gemini and prints
`conversation_id: <id>`, a blank line, then Gemini's reply. A `status:` line
means the turn failed; a `denied:` line names tools Gemini was refused.

```sh
~/.claude/skills/gemini/scripts/ask [-r ID] [-m MODEL] \
  [--mode plan|accept-edits|auto] [--add-dir DIR]... [-t SECONDS] [PROMPT]
```

- The prompt is the last argument (after `--` when it starts with `-`), or
  stdin (a quoted heredoc for long ones).
- `-m`: default `gemini-helium-high`; `agy models` lists others.
- `-t`: time limit for the whole call, default 540.

## Asking

- Run it from the current directory, without `cd`: Gemini works in it and
  reads its files. Point it at files instead of pasting their contents. In
  `plan` mode Gemini runs no commands: put a command's output (`git diff`) in
  a file.
- Content not on disk goes in a file in the scratchpad, passed with
  `--add-dir <scratchpad>`, as does any directory outside the current one.
- Write a self-contained prompt: Gemini has none of this conversation. Say
  what to look at, what the change is for, and what kind of answer you want.
- Never send secrets (`.env` files, tokens, credentials).
- Set the Bash tool's timeout to 600000. Run a long review in the background
  and carry on meanwhile.

## Follow-ups

- Keep the conversation id of each topic. A follow-up on the same topic goes
  to that conversation with `-r <id>`, with the same `-m` and `--add-dir`; a
  new topic starts a new one.
- Pass the user's follow-up on as they put it, plus any context Gemini lacks.
- Give the user the id, so they can continue with `agy -r <id>`.
- agy ends a turn at the first refused tool; `ask` then asks Gemini twice to
  answer without it. An empty reply with a `denied:` line means that failed:
  tell the user, and offer a mode that allows the tool.

## Modes

- `plan` (default): read-only. Gemini reads files, and deny rules refuse
  writes, commands, MCP tools and URL execution. A refusal there comes back
  in the reply, not on a `denied:` line.
- `accept-edits`: Gemini also edits files; commands are refused.
- `auto`: Gemini also runs any command, unsupervised.

Use `accept-edits` or `auto` only when the user asks Gemini itself to change
files or run commands, and only the lesser of the two that does the job.
Afterwards, show what changed (`git status`, `git diff`).

## Reporting

Show Gemini's reply as it is, not paraphrased, under a line naming Gemini and
the conversation id. Where you disagree or know better, say so after it, as
your own view.
