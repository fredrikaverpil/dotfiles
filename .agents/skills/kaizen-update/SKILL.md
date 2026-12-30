---
name: kaizen-update
description: Update kaizen. Bump each flake input in its own commit, check every upstream issue tracked in kaizen/docs/issues.md, look for supply-chain red flags, and report what was fixed and what's new, tersely.
user-invocable: true
disable-model-invocation: true
---

# kaizen update

Bump the dotfiles flake's inputs one at a time. Check each one for fixes to
tracked workarounds and for notable features. End with a terse report.

Arguments, all optional: input names to limit the run to (default: every root
input in `flake.lock`).

## Ground rules

- Run on a kaizen host (`/etc/kaizen` exists), on `main` in the dotfiles
  checkout, with a clean tree. If `main` is behind `origin/main`, ask before
  pulling.
- Commit onto `main`, one commit per input. Use the `git-commit` skill. Never
  push.
- Never rebuild or switch. `nix build` is fine; the user rebuilds.
- Read `kaizen/docs/issues.md` with the Read tool first, so
  `kaizen/AGENTS.md` loads the kaizen docs.
- The scripts in `.agents/skills/kaizen-update/scripts/` (`$S` below) do the
  building, diffing and lookups. Read a script's header comment before its
  first use; don't rewrite what a script does. Each takes the run dir
  (`$RUN`, `<scratchpad>/kaizen-update`) first and keeps its full output
  there, under the paths it prints.
- Keep raw output out of the context: read the summaries the scripts print,
  and grep or `head` the files they name rather than reading them whole.

## 1. Start

In parallel:

- In the background: `$S/bump $RUN && $S/vulnix-diff $RUN` builds both
  kaizen hosts at HEAD and scans them for known vulnerabilities, the
  baselines every later diff compares against. Also in the background,
  `$S/checks $RUN` records the devshell checks' baseline.
- In the foreground: `$S/issues-status` (about 5 s).

`bump` reports wily as built without its work config when the private
submodule isn't checked out. Pass that on in the report.

## 2. Tracked issues

Compare `issues-status` with each `issues.md` entry's status line. It reports
every linked issue and PR, and for merged PRs and the commits on an
*Upstream* line whether the latest release and renoir's pin include them
(`yes`, `no` or `unknown`; check an `unknown` by hand as `issues.md` ›
*Checking status* says). Note every status that changed, and anything an
entry dates ("still present on … (2026-11-16)").

It also lists the upstream `TODO: drop once …` comments. Flag one that has
no entry in `issues.md`.

This tells you what to look for in the bumps. Status changes that don't
depend on a bump go in one `docs(kaizen): refresh upstream status in
issues.md` commit, made before the bumps.

## 3. Bump each input

Go in this order, so each diff belongs to a single input:

1. nixpkgs: `nixos-unstable`, `nixos-stable`, `nixpkgs-darwin-unstable`,
   `nixpkgs-darwin-stable`, `nixos-raspberrypi`.
2. The inputs that follow them: `home-manager-*`, `nix-darwin`, `disko`.
3. The rest: `llm-agents`, `zen-browser`, `dux-calendar`, and any input added
   since this was written.

For each input, run `$S/bump $RUN <input>` once the baseline is done. It
bumps, applies the 3-day cooldown to inputs outside nixpkgs (most
compromised releases are caught within days; nixpkgs packages reach a
channel through review and Hydra), builds both kaizen hosts, evaluates the
others and prints:

- the rev range, and the cooldown's pick when it held the input back, with
  the skipped commits whose titles mention security (`skipped:`)
- the lock graph and sub-input revs; outside nixpkgs, also `nixConfig`, the
  compare stats, authors new to the repo and releases in range
- per kaizen host: `unchanged`, or the closure diff: the packages kaizen
  uses, those `issues.md` names, Qt, the kernel, compositors, firmware,
  major jumps and new packages (every version change outside nixpkgs)
- what a kaizen host builds locally (not in any cache: expect a longer run)
- for Darwin and the Pi: unchanged, or changed and evaluating

Pass `--latest` only when I ask for the newest rev.

Then, by what it printed:

1. **Cooldown:** when it held the input or picked an older rev, it must not
   keep a known vulnerability that a skipped release fixes. Take the newest
   (restore `flake.lock`, re-run with `--latest`, say so in the report) when
   a `skipped:` line is a security fix, or when an advisory (GHSA or OSV, as
   in step 5) affects a version the cooldown locks and a skipped release
   fixes it. Those versions are the closure diff's new side, or when held,
   the input's packages in `$RUN/<host>.out`'s closure.

2. **`unchanged` or `held by cooldown`:** note it for the report; `flake.lock`
   is as HEAD. Next input.

3. **Both kaizen hosts `unchanged`:** the input reaches only the other
   platforms. Skip steps 4–8: if every host evaluated and `bump` flagged
   nothing (lock graph, `nixConfig`, compare status, new authors), commit
   the bump right away.

4. **What changed:** for each kept package from nixpkgs whose version
   changed, skim its upstream release notes for that range
   (`gh release view <tag> -R <repo> --json body --jq .body | head -80`), or
   the commit titles when it has no releases (nixpkgs builds umbriel from a
   commit: compare `pkgs.umbriel.src.rev`). For other inputs, the commit
   titles: `gh api repos/<owner>/<repo>/compare/OLD...NEW --jq
   '.commits[].commit.message | split("\n")[0]' | head -60`. Look for:
   - fixes to tracked issues
   - breaking changes
   - features kaizen could use, such as a compositor feature that fills a
     gap kaizen covers with an external tool, or an optional backend feature
     or capability flag in `kaizen/README.md` › Compositors

5. **Supply chain:** these checks flag what needs a closer look; they can't
   show a bump is safe, and won't catch a well-hidden backdoor in a nixpkgs
   package. Report "nothing flagged", never "safe". Handle downloaded code as
   the `dependabot-review` skill's *Handling untrusted code* says, and judge
   diffs by its *Red flags*.
   - **From `bump`:** a lock graph change (a new or removed node, a changed
     `type`, `owner`, `repo`, `url` or `follows`), a changed `nixConfig` (a
     new substituter or trusted key decides who may serve prebuilt
     binaries), a compare status other than `ahead` (rewritten history), and
     authors new to the repo outside its update bots.

   - **Code diff and package releases** (inputs outside nixpkgs): read the code
     diff, not only the commit titles. For llm-agents, the packages the hosts
     install (the `llmAgents` lists under `nix/`) and the shared parts
     (`flake.nix`, `lib/`, CI, cache and publishing setup). Flag a `src` URL,
     owner or domain that changed; a hash that changed while the version did
     not; new fetches, network access, or code that downloads or runs something
     in build phases, `postInstall` or wrappers. For each package whose version
     changed, check its upstream release: published less than 3 days before its
     rev was locked; a release author, npm maintainer or PyPI uploader that
     differs from the previous version's; provenance the previous version had
     and this one lacks (npm `dist.attestations`, PyPI integrity); advisories,
     malware ones included (`MAL-…`):
     `gh api '/advisories?affects=<pkg>@<version>'` and OSV
     (`curl -s https://api.osv.dev/v1/query -d '{"package":{"name":"<pkg>","ecosystem":"<npm|PyPI|Go|crates.io>"},"version":"<version>"}'`).

     When `bump` lists more than 20 files or a sub-input changed (llm-agents,
     dux-calendar), hand this check to a `general-purpose` subagent in the
     background; this skill counts as my asking for one. Give it the repo, both
     revs, the files list `bump` wrote, the changed packages with their
     versions, the checks above, and the path to the `dependabot-review` skill
     for its *Handling untrusted code* and *Red flags*. Ask for at most 20 lines
     back: one line per flag with its evidence (file and line, or URL), then
     what it read; or `nothing flagged` and what it read. Do step 4 while it
     runs, and wait for its verdict before committing.

   - **New packages:** every `new:` line needs a reason, such as a new
     dependency of a package that changed or a split output. Flag one you
     can't explain.

   Look closer at each flag: read the change behind it, and for a prebuilt
   binary check that the fetched asset is upstream's (its sha256 against the
   GitHub release `digest`; a `fetchzip` hash is of the unpacked tree, so
   download the file to compare). Report flags you cleared, with why. If a
   flag stays, don't commit the bump: restore `flake.lock` from HEAD, keep
   the evidence for the report, and go on with the next input.

6. **Validate:** when the bump changed Quickshell, Qt, niri, umbriel or Go
   (`nixos-unstable`), run `$S/checks $RUN`. It prints each check's status
   against the baseline and the count of new log lines.

7. **On failure** (`bump` prints the log of a failed eval or build):
   - **A patch no longer applies because upstream includes it:** drop the
     patch, its overlay line and its `issues.md` entry in this same commit.
   - **An upstream change needs a small adaptation:** make it in this
     commit, then run `$S/checks $RUN`.
   - **Anything bigger:** restore `flake.lock` from HEAD, note the failure
     for the report, and go on with the next input.

8. **issues.md:** update every status line this bump changes. If a
   workaround becomes droppable but still builds, don't drop it here,
   because dropping one needs a rebuild and a test on the host. List it in
   the report instead.

9. **Commit:** `chore(nix): bump <input>`. Keep the body terse: the rev
   range, the versions that matter on kaizen hosts, issue status changes,
   and any adaptation. Say so when no tracked workaround becomes droppable,
   and name the rev a cooldown held the input at. Commit `flake.lock`, plus
   `issues.md` and any adaptation the bump forced.

## 4. Report

Before writing it, run `$S/bump $RUN && $S/vulnix-diff $RUN` again: `bump`
builds the tree as committed (the latest build may be a reverted bump), and
`vulnix-diff` scans it and prints the CVEs the baseline lacks, per package.
vulnix matches by name and version, so mention any that nixpkgs patches
already cover.

Keep the report terse. Leave out sections with nothing in them, and leave out
inputs whose bump made no change a user would notice.

```md
## kaizen update YYYY-MM-DD

<n> commits on main, not pushed. Rebuild: renoir, wily. Pending: zap,
plumbus, rpi5-homelab builds on their platform.

### Inputs
- nixos-unstable (12-12 → 12-18): niri 26.04 → 26.12, quickshell 0.3.2 → 0.4.0
- llm-agents: claude-code 2.4.1 → 2.5.0
- unchanged: dux-calendar

### Fixed upstream
- Quickshell #1293: in v0.4.0, now in nixos-unstable; patch droppable

### Worth knowing
- niri 26.12: <feature>. Could replace <kaizen piece>.

### Supply chain
- llm-agents: cooldown, locked 9f2c1ab (12-15); newest was 12-19
- zen-browser: src moved to a new GitHub owner; bump reverted
- vulnix: renoir +1 (libfoo CVE-2026-12345)
- nothing flagged: <inputs checked>

### Problems
- qml-lint: 2 new warnings in modules/bar/… (baseline: 7)
- zen-browser: build fails (<reason>); bump reverted

### Next
- Rebuild renoir and wily, then `kaizen reload --restart` and `kaizen doctor`
- Drop the droppable workarounds? (one commit each)
- Supply-chain flags: review the evidence, then bump or hold each input?
- Quickshell or Qt changed: run `shell-perf` on the previous commit for a new
  baseline?
```

End by asking which droppable workarounds to remove. Remove each in its own
commit, together with its `issues.md` entry.
