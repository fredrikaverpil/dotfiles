---
name: explain
description: >-
  Re-explain a previous answer, plan, diff, or subsystem in plain words, short
  bullets, and an ASCII diagram. Use when output is dense, hand-wavy, or hard
  to follow.
user-invocable: true
disable-model-invocation: true
---

# Explain

Re-explain the target (the previous response, a plan note, a diff, or a named
file/subsystem) so a human understands it on the first read. Read-only — do not
edit files.

## Format

1. **Summary:** 1–2 sentences on what it does and why it exists.
2. **How it works:** short bullets in plain words. Define any non-obvious
   jargon; cut filler and hedging.
3. **Diagram:** a compact ASCII diagram of data flow, control flow, or state
   transitions whenever more than two components or stages interact.
4. **Watch out for:** the non-obvious parts — invariants, edge cases, coupling,
   or failure modes.

$ARGUMENTS
