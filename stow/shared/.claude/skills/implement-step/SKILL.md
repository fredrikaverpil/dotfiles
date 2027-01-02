---
name: implement-step
description: >-
  Implement one well-scoped step end-to-end: build, verify, commit locally,
  run a blind self-review, and fold fixes into the commit. Stops before push
  or PR.
user-invocable: true
disable-model-invocation: false
---

# Implement Step

Execute one clear, well-scoped step (from a plan note or a self-contained
request) through local commit and blind review, then hand back before pushing
or opening a PR.

## Procedure

1. **Confirm scope:** read the step, its planned tests, and any
   **Verification** (from the active plan note or prompt). If requirements,
   design, or verification are ambiguous, stop and ask before editing.
2. **Implement and verify:** make the change, run tests, linters, and builds,
   and run the planned **Verification** (non-test check) if defined.
3. **Commit locally:** commit as atomic logical change(s) following
   `git-commit` (and the two-commit bugfix rule when fixing a bug), so the
   reviewer evaluates an immutable diff.
4. **Blind review:** run `self-review` in its default blind subagent mode
   against the landed commit range and plan note (if any).
5. **Fold fixes:** fix findings that matter, re-run tests and verification, and
   fold the fixes into the commit(s) that introduced them (not as a separate
   review-fix commit). Cap at 2 review passes; if issues remain, stop and
   report them.
6. **Report:** summarize the commit(s), test/verification output, and any
   remaining review notes. Do not push or open a PR unless asked. (When
   invoked from `plan-loop`, return to `plan-loop` for plan-note updates and
   deciding whether to continue.)

$ARGUMENTS
