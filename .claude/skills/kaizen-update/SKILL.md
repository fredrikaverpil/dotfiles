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
  `kaizen/AGENTS.md` loads the kaizen docs. Its
  *Checking status* section says how to check each kind of upstream; follow
  it instead of guessing.
- Keep scratch files (rev tables, out paths, logs) in the session scratchpad.

## 1. Baseline

1. Record each root input's rev and date:

   ```sh
   nix flake metadata --json | jq -r '.locks as $l | $l.nodes.root.inputs
     | to_entries[] | $l.nodes[.value].locked as $k
     | "\(.key)\t\($k.owner)/\($k.repo)\t\($k.rev)\t\($k.lastModified | todate)"'
   ```

2. Build both kaizen hosts and keep the out paths. Each later diff compares
   against them:

   ```sh
   nix build --no-link --print-out-paths .#nixosConfigurations.renoir.config.system.build.toplevel
   nix build --no-link --print-out-paths '.?submodules=1#nixosConfigurations.wily.config.system.build.toplevel'
   ```

   Use the `?submodules=1` form only when `git submodule status` shows the
   private submodule checked out (no leading `-`). Otherwise use `.#` and report
   the wily build as missing its work config.

3. Run the devshell checks and record which ones fail before the bump:
   `nix develop .# -c qml-lint`, `qml-test`, `requires-check`,
   `compositor-test`. `issues.md` lists the warnings to expect.

4. Scan both baseline closures for known vulnerabilities, to diff against at
   the end (see [Report](#4-report)):

   ```sh
   nix run u#vulnix -- --json <out-path> > <scratchpad>/vulnix-<host>-0.json
   ```

   It takes a minute or two per host and exits 2 when it finds anything,
   which it always does: it matches by name, so the baseline holds false
   positives (Haskell's `Diff` as Drupal's).

## 2. Tracked issues

For every entry in `issues.md`, check the current upstream state with `gh`:
whether the issue or PR is still open or merged, its merge commit, and whether
a release contains it (`git tag --contains`, `gh api …/compare`). Fetch the
local clones under `~/code/public/` first. Note every status that changed, and
anything an entry dates ("still present on … (2026-11-16)").

Run `rg --hidden 'TODO:'` too. If an upstream `TODO: drop once …` has no
entry in `issues.md`, flag it in the report.

This tells you what to look for in the bumps. Status changes that don't depend
on a bump go in one `docs(kaizen): refresh upstream status in issues.md`
commit, made before the bumps.

## 3. Bump each input

Go in this order, so each diff belongs to a single input:

1. nixpkgs: `nixos-unstable`, `nixos-stable`, `nixpkgs-darwin-unstable`,
   `nixpkgs-darwin-stable`, `nixos-raspberrypi`.
2. The inputs that follow them: `home-manager-*`, `nix-darwin`, `disko`.
3. The rest: `llm-agents`, `zen-browser`, `dux-calendar`, and any input added
   since this was written.

For each input:

1. **Bump:** `nix flake update <input>`. If `flake.lock` doesn't change, note
   it as unchanged and move on.

   Inputs outside nixpkgs get a 3-day cooldown, unless I ask for the latest:
   if the new rev is younger than 3 days, lock the newest commit on its branch
   that is at least 3 days old instead, and note it for the report. Most
   compromised releases are caught within days. nixpkgs needs none: packages
   reach a channel through review and Hydra, days after upstream releases
   them.

   ```sh
   nix flake lock --override-input <input> github:<owner>/<repo>/<rev>
   ```

2. **Build:** build both kaizen hosts again, then diff each against its last out
   path: `nix store diff-closures OLD NEW`. The new path becomes the next
   input's baseline. Hosts the input doesn't reach come back cached with an
   empty diff. For Darwin and Raspberry Pi hosts, evaluate only, and report
   their builds as pending on their own platform:

   ```sh
   nix eval --raw .#darwinConfigurations.<host>.system.drvPath
   nix eval --raw .#nixosConfigurations.rpi5-homelab.config.system.build.toplevel.drvPath
   ```

3. **What changed:**
   - nixpkgs inputs: don't read the commit log. Use the closure diff. Keep
     these packages:
     - packages kaizen uses (`kaizen/nix/`, plugin modules, the `requires`
       files)
     - packages `issues.md` names
     - the compositors, Qt, Quickshell, PipeWire, the kernel and firmware
     - major version jumps of anything else

     For each kept package whose version changed, read its upstream release
     notes for that range: `gh release view`, or the local clone's
     `git log --oneline OLD..NEW` when it has no releases (nixpkgs builds
     umbriel from a commit: compare `pkgs.umbriel.src.rev`).

   - Other inputs: `gh api repos/<owner>/<repo>/compare/OLD...NEW --jq
     '.commits[].commit.message | split("\n")[0]'`, plus any releases in
     range.

   - Look for:
     - fixes to tracked issues
     - breaking changes
     - features kaizen could use, such as a compositor feature that fills a
       gap kaizen covers with an external tool, or an optional backend
       feature or capability flag in `kaizen/README.md` › Compositors

4. **Supply chain:** look for signs of a compromised input or package. These
   checks flag what needs a closer look; they can't show a bump is safe, and
   won't catch a well-hidden backdoor in a nixpkgs package (reading every
   source diff of a nixpkgs bump isn't feasible). Report "nothing flagged",
   never "safe". Handle downloaded code as the `dependabot-review` skill's
   *Handling untrusted code* says, and judge diffs by its *Red flags*.

   - **Lock graph:** compare `flake.lock` with HEAD's. Flag a new or removed
     node, a node whose `type`, `owner`, `repo` or `url` changed, and a changed
     `follows`:

     ```sh
     f='.nodes | to_entries[] | {key, o: .value.original, i: .value.inputs} | tojson'
     diff <(git show HEAD:flake.lock | jq -r "$f") <(jq -r "$f" flake.lock)
     ```

   - **Flake config:** for inputs outside nixpkgs, diff `flake.nix`'s
     `nixConfig` between the two revs. Flag any new substituter or trusted
     key: it decides who may serve prebuilt binaries.

   - **Inputs outside nixpkgs:** read the code diff, not only the commit
     titles (`gh api repos/<owner>/<repo>/compare/OLD...NEW`, or a blobless
     clone in the scratchpad for a large one). For llm-agents, read the
     packages the hosts install (the `llmAgents` lists under `nix/`) and the
     shared parts (`flake.nix`, `lib/`, CI, cache and publishing setup). Flag:
     - a `src` URL, owner or domain that changed
     - a hash that changed while the version did not
     - new fetches, network access, or code that downloads or runs something
       in build phases, `postInstall` or wrappers
     - commits by an author new to the repo outside its update bots

   - **Package releases:** for each package whose version changed and that
     comes from an input outside nixpkgs, and for each kept nixpkgs package,
     check the upstream release:
     - published less than 3 days before its rev was locked
     - a release author, npm maintainer or PyPI uploader that differs from
       the previous version's
     - provenance the previous version had and this one lacks (npm
       `dist.attestations`, PyPI integrity)
     - advisories, malware ones included (`MAL-…`):
       `gh api '/advisories?affects=<pkg>@<version>'`, and OSV with
       `curl -s https://api.osv.dev/v1/query -d '{"package":{"name":"<pkg>","ecosystem":"<npm|PyPI|Go|crates.io>"},"version":"<version>"}'`

   - **New packages:** every `∅ → x` in a closure diff needs a reason, such as
     a new dependency of a package that changed or a split output. Flag one you
     can't explain.

   Look closer at each flag: read the change behind it, and for a prebuilt
   binary check that the fetched asset is upstream's (its sha256 against the
   GitHub release `digest`; a `fetchzip` hash is of the unpacked tree, so
   download the file to compare). Report flags you cleared, with why. If a
   flag stays, don't commit the bump: restore `flake.lock` from HEAD, keep the
   evidence for the report, and go on with the next input.

5. **Validate:** when the bump changed Quickshell, Qt, niri, umbriel or Go in
   the devshell (`nixos-unstable`), re-run the step 1 checks and compare them
   to the baseline.

6. **On failure:**
   - **A patch no longer applies because upstream includes it:** drop the
     patch, its overlay line and its `issues.md` entry in this same commit.
   - **An upstream change needs a small adaptation:** make it in this commit,
     then re-run the checks.
   - **Anything bigger:** restore `flake.lock` from HEAD, note the failure for
     the report, and go on with the next input.

7. **issues.md:** update every status line this bump changes. If a workaround
   becomes droppable but still builds, don't drop it here, because dropping
   one needs a rebuild and a test on the host. List it in the report instead.

8. **Commit:** `chore(nix): bump <input>`. Keep the body terse: the rev range,
   the versions that matter on kaizen hosts, issue status changes, and any
   adaptation. Say so when no tracked workaround becomes droppable, and name
   the rev a cooldown held the input at. Commit `flake.lock`, plus `issues.md`
   and any adaptation the bump forced.

## 4. Report

Before writing it, scan the final out paths with vulnix as in step 1 and diff
the CVE IDs against the baseline scans. Report only new ones on kaizen hosts,
with the package they affect; vulnix matches by name and version, so mention
any that nixpkgs patches already cover.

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
