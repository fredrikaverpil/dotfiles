---
name: git-commit
description: >-
  This skill should be used BEFORE running any git commit command. Triggers when
  about to run `git commit`. Ensures commit messages follow Conventional Commits
  specification.
---

# Git Commit Messages

Write commit messages following the Conventional Commits specification.

## Format

```
<type>(<scope>): <description>

[optional body]

[optional footer(s)]
```

## Types

| Type       | Purpose                                                 |
| ---------- | ------------------------------------------------------- |
| `feat`     | New feature                                             |
| `fix`      | Bug fix                                                 |
| `docs`     | Documentation only                                      |
| `style`    | Code style (formatting, no logic change)                |
| `refactor` | Code change that neither fixes a bug nor adds a feature |
| `perf`     | Performance improvement                                 |
| `test`     | Adding or correcting tests                              |
| `build`    | Build system or external dependencies                   |
| `ci`       | CI configuration                                        |
| `chore`    | Maintenance tasks                                       |
| `revert`   | Reverts a previous commit                               |

## Rules

1. Use imperative mood in description ("add feature" not "added feature")
2. Do not end description with a period
3. Keep the commit title and body lines to a maximum of 72 characters.
4. Separate subject from body with a blank line
5. Use the body to explain motivation, intent, nuances, gotchas, or background
   behind the change — not a paraphrase of the diff. Do not rely on that
   additional details can live in a separate ticket/issue somewhere. Make the
   commit body paint the whole picture. The commit body is where the details
   live; the PR description stays terse and leaves them here (see the
   `pr-style` skill).
6. When the body cites specifics from documentation (a deprecation notice, a
   warning, a recommendation, a quote; e.g. from a README, migration guide,
   changelog, release notes or docs page), link to the exact document,
   anchored to the section where possible, so the reviewer can read it
   themselves. This is about cited claims, not about linking every mentioned
   function, library or project. Commit messages are plain text, so use
   numbered references, not markdown links, with each URL on its own line at
   the end of the body (before any Linear line) and never wrapped:

   ```text
   Its README [1] warns that the two-way propagator "can result in
   100% tracing when the parent context has a deferred tracing
   decision".

   [1] https://github.com/org/repo/blob/main/pkg/README.md#caveats
   ```
7. If the repo is private, ask me for the Linear issue number before committing.
   If there is a Linear issue, include it as the last line in the commit body,
   with a Linear-compatible
   ["magic word"](https://linear.app/docs/github#magic-words) verb before it
   (e.g., `fixes XY-123` or `r). If there isn't one, ask whether to create one.
8. Keep `git add` and `git commit` as separate commands (do not chain with
   `&&`), and write multi-line commit messages to a file and pass
   `git commit -F <file>` so prefix-based command approvals continue to match.

## Breaking Changes

Add **!** after type/scope or include **BREAKING CHANGE:** in footer:

```
feat(api)!: remove deprecated endpoints

BREAKING CHANGE: The /v1/users endpoint has been removed.
```

## Scope

Optional. Use to specify area of change (e.g., `api`, `ui`, `auth`, `db`).

## Branch Naming

When creating a new branch, name it `<type>/<kebab-description>` using the
same types as commit messages (e.g., `feat/add-user-auth`,
`fix/broken-symlinks`).

Exception: when the environment has already assigned a branch (e.g.,
`claude/...` branches in Claude cloud sandbox sessions), keep it — never
rename it or create a differently named branch to match this convention.

## Identity, Signing and Attribution

Git identity and commit signing are configured by the environment (gitconfig
on developer machines, a SessionStart hook in cloud sandboxes) — leave both to
it:

1. The message describes the change only: no `Co-Authored-By`, no "Generated
   with" lines, no session links or model names.
2. Let git resolve the author from config — commit without `--author` or
   `-c user.name=...`/`-c user.email=...`.
3. Let git resolve signing from config — commit without `-S`, `--gpg-sign` or
   `--no-gpg-sign`, and leave signing-related config as it is.
