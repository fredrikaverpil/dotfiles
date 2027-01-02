# kaizen issues

Overview of upstream bugs tracked or worked around by kaizen and the shared
toolchain ([`nix/shared/toolchain.nix`](../../nix/shared/toolchain.nix)), via
patches, overrides, or `TODO`s.

> [!NOTE]
>
> Run `rg --hidden 'TODO:'` to find all `TODO` comments across the repo.

## Checking status

The `kaizen-update` skill's `issues-status` script runs these checks for every
entry.

- **Merged vs. released:** A merged commit is still unreleased until a release
  tag contains it. `gh api repos/OWNER/REPO/compare/SHA...TAG --jq .status`
  returns `ahead` or `identical` when `TAG` contains `SHA`.
- **Pinned version:** Hosts receive Quickshell and other upstream packages
  through nixpkgs, so a release reaches them only once the pin includes it:
  compare `nix eval --raw .#nixosConfigurations.<host>.pkgs.quickshell.version`
  against `gh release list -R quickshell-mirror/quickshell`.
- **nixpkgs:** A merged PR or commit reaches hosts only once the flake pin
  includes it. `gh api repos/NixOS/nixpkgs/compare/SHA...REV --jq .status`
  returns `ahead` or `identical` when `REV` (a branch or commit in
  `flake.lock`) contains `SHA`.

Status values: `open`, `merged (unreleased)`, `released (drop the workaround)`,
`not planned`, `unreported`.

## Quickshell

### App ID set after the app is constructed

- **Workaround:**
  [`quickshell-desktop-file-name.patch`](../nix/quickshell-desktop-file-name.patch),
  applied by the overlay in [`nix/default.nix`](../nix/default.nix).
- **Upstream:** issue
  [#1293](https://github.com/quickshell-mirror/quickshell/issues/1293), fixed
  by our PR [#1328](https://github.com/quickshell-mirror/quickshell/pull/1328)
  (`9b0f339`); the issue remains open.
- **Status:** merged (unreleased); latest release is v0.3.2.
- **Drop when:** nixpkgs includes a Quickshell release newer than v0.3.2.

### Failed Get of an optional D-Bus property logs a warning

- **Workaround:**
  [`quickshell-optional-property-failed.patch`](../nix/quickshell-optional-property-failed.patch),
  applied by the overlay in [`nix/default.nix`](../nix/default.nix).
- **Upstream:** issue
  [#862](https://github.com/quickshell-mirror/quickshell/issues/862).
- **Status:** open; no fix on `master`.
- **Drop when:** a Quickshell release treats `Failed` the same as `InvalidArgs`.

### WlSessionLock emits no lockStateChanged on unlock

- **Workaround:**
  [`quickshell-session-lock-unlock.patch`](../nix/quickshell-session-lock-unlock.patch),
  applied by the overlay in [`nix/default.nix`](../nix/default.nix); also
  `finishUnlock()` in
  [`modules/lock/Service.qml`](../stow/.config/quickshell/kaizen/modules/lock/Service.qml)
  releases the session lock before clearing `lockRequested`.
- **Upstream:** issue
  [#1230](https://github.com/quickshell-mirror/quickshell/issues/1230), closed
  by PR [#1289](https://github.com/quickshell-mirror/quickshell/pull/1289)
  (`18c95fa`).
- **Status:** merged (unreleased).
- **Drop when:** nixpkgs includes a Quickshell release newer than v0.3.2; then
  check whether `finishUnlock()` still needs its ordering and update its
  comment.

### Placeholder types in the qmltypes on Qt 6.12

- **Symptom:** `qml-lint` and `qmlls` emit
  `Member "values" not found on type "UntypedObjectModel"` and
  `Could not find property` on `margins.*`. Each Quickshell module's
  `.qmltypes` declares core types it depends on as empty opaque placeholders,
  which `qmllint` mistakes for the real types. Those errors also mask later
  warnings in the same function.
- **Workaround:** the devshell in
  [`nix/devshells.nix`](../../nix/devshells.nix) points `QML_IMPORT_PATH` at a
  copy of Quickshell's metadata that
  [`quickshell-qmltypes.py`](../nix/quickshell-qmltypes.py) strips of every
  placeholder that another module defines for real. The copy is text only, so
  Quickshell still comes from the binary cache, and the macOS devshell, which
  cannot build Quickshell, still works.
- **Upstream:** `2b4501a` ("build: expose dependency metatypes in light dep")
  on `master`; no issue filed.
- **Status:** merged (unreleased); latest release is v0.3.2.
- **Drop when:** the pinned Quickshell includes `2b4501a`; then point
  `QML_IMPORT_PATH` at `${quickshell}/lib/qt-6/qml` again, delete the script,
  and check that `qml-lint` still passes.

## Qt

### qmllint misses a singleton with a relative path

- **Symptom:** When passed a relative path, `qmllint` 6.12 warns
  `Type X not declared as singleton in qmldir but using pragma Singleton` even
  when the file's own `qmldir` declares it. For a module `Foo/` containing
  `singleton S 1.0 S.qml`, `qmllint Foo/S.qml` warns while
  `qmllint $PWD/Foo/S.qml` succeeds.
- **Workaround:** `qml-lint` in [`flake.nix`](../../flake.nix) passes absolute
  paths.
- **Upstream:** unreported.
- **Drop when:** never needed—absolute paths are harmless; keep them unless
  they get in the way.

### Markdown drops a list item that starts with HTML

- **Symptom:** In Qt 6.12's `QTextMarkdownImporter`, starting a list item or
  block quote with inline HTML or an HTML entity breaks that item out of its
  list or quote. If it is the first item in a list, the entire list loses its
  bullets and the next item logs
  `attempted to insert into a list that no longer exists`. Because the
  incident investigator's `Format.literals` wraps inline code and URLs in HTML
  spans, items like `- \`foo\` does…` hit this on every render.
- **Workaround:** `Format.literals` in
  [`plugins/incident-investigator/Format.js`](../stow/.config/quickshell/kaizen/plugins/incident-investigator/Format.js)
  inserts a literal U+200B zero-width space before any span immediately
  following a list or quote marker (using `&#8203;` would trigger the same HTML
  bug). Copying affected lines includes the zero-width space.
- **Upstream:** unreported; still present on `qtbase`'s `dev` branch
  (2026-12-20).
- **Drop when:** a pinned Qt version preserves the list without the zero-width
  space.

## Calendar

### dux-calendar in nixpkgs lags upstream

- **Workaround:** the `dux-calendar` input in [`flake.nix`](../../flake.nix),
  whose `mkDcal` builds `dcal` in
  [`nix/plugins/calendar/default.nix`](../nix/plugins/calendar/default.nix).
- **Upstream:** nixpkgs'
  [`dux-calendar`](https://github.com/NixOS/nixpkgs/blob/master/pkgs/by-name/du/dux-calendar/package.nix).
- **Status:** `nixos-unstable` has 2.2.0, `nixos-stable` 2.1.2 (2026-12-30).
  Both lack v2.2.2's `golang.org/x/net` bump for GO-2026-6860 and its CalDAV fix
  that keeps the rest of a series when one day changes.
- **Drop when:** `nixos-unstable` has 2.2.2 or later
  (`nix eval --raw .#nixosConfigurations.renoir.pkgs.dux-calendar.version`);
  then install `unstable.dux-calendar` on every host, remove the input, and
  check that both kaizen hosts build and that the calendar still syncs.

## Outside kaizen

Workarounds in the repository's `nix/` and `stow/` trees carried by kaizen
hosts.

### Chromium and Electron fall back to basic_text on niri and umbriel

- **Workaround:** `withGnomeLibsecret` in
  [`nix/shared/overlays/default.nix`](../../nix/shared/overlays/default.nix);
  see [`README.md`](../README.md) › Session for details.
- **Upstream:**
  [electron#39789](https://github.com/electron/electron/issues/39789), fixed by
  [electron#49054](https://github.com/electron/electron/pull/49054), which adds
  async `safeStorage` functions that each app must adopt;
  [vscode#285777](https://github.com/microsoft/vscode/issues/285777) (closed as
  not planned);
  [vscode#187338](https://github.com/microsoft/vscode/issues/187338), fixed by
  [vscode#353555](https://github.com/microsoft/vscode/pull/353555) for 1.152.0.
  VS Code is not installed here; it is the first major app to adopt the async
  API.
- **Status:** open. electron#49054 first shipped in Electron 42, with no
  backport. VS Code's fix detects the keyring on i3 in Insiders 1.152.0 but is
  not in a stable release yet. No wrapped app is known to use the async API,
  and whether it detects niri and umbriel is unverified.
- **Drop when:** per app, once all of these hold. Keeping the wrapper costs
  nothing, so never drop it casually: an app that encrypted secrets using the
  keyring is locked out of them if, without the flag, it picks another store.
  - The app runs Electron 42 or newer.
  - It stores its secrets through the async `safeStorage` functions
    (`encryptStringAsync`, `decryptStringAsync`); bumping Electron alone
    changes nothing.
  - Launched unwrapped under niri and umbriel, it finds gnome-keyring and still
    reads its existing secrets after a restart.

### Proton Authenticator's desktop entry ID has a space

- **Workaround:** `symlinkJoin` renames `Proton Authenticator.desktop` to
  `proton-authenticator.desktop` in
  [`nix/shared/system/linux-desktop.nix`](../../nix/shared/system/linux-desktop.nix).
  `uwsm-app` rejects IDs containing spaces (`Invalid Desktop Entry ID`) and
  will not support them
  ([uwsm#116](https://github.com/Vladimir-csp/uwsm/issues/116), not planned).
- **Upstream:**
  [ProtonMail/WebClients#552](https://github.com/ProtonMail/WebClients/issues/552).
- **Status:** open.
- **Drop when:** an upstream release removes the space from the desktop entry
  filename.

### LightCraft lacks fixes for the X100VI

- **Symptom:** `renoir` installs `lightcraft` 0.22.0 from nixpkgs (upstream
  is at v0.24.0) in
  [`nix/hosts/renoir/configuration.nix`](../../nix/hosts/renoir/configuration.nix)
  to test Fujifilm X100VI RAF files (40 MP X-Trans CMOS 5 HR, the same sensor
  as the X-T5). Fujifilm fixes reach `renoir` only via nixpkgs.
- **Workaround:** None. Since v0.22.0
  ([#3414](https://github.com/storytold/lightcraft/pull/3414)), upstream's flake
  builds offline again, so `renoir` could track upstream directly, at the cost
  of compiling locally on every bump.
- **Wanted for the X100VI:**
  - Improved X-Trans demosaicing with less false color: the current algorithm
    shifts colors in fine textures and causes magenta fringing on clipped
    highlights
    ([#3451](https://github.com/storytold/lightcraft/issues/3451)).
    [#2926](https://github.com/storytold/lightcraft/pull/2926) was closed
    unmerged because demosaicing moved to
    [storytold/craft-libs](https://github.com/storytold/craft-libs)
    (`craft_develop::sensor::demosaic`); no replacement PR exists there yet.
  - Film simulations as looks
    ([#380](https://github.com/storytold/lightcraft/issues/380)):
    [#3339](https://github.com/storytold/lightcraft/pull/3339) (`d8a3d96`) adds
    the eleven X-T5 simulations (same sensor), building on the X-T4 looks in
    [#2445](https://github.com/storytold/lightcraft/pull/2445) (`f5d7a0d`); both
    are merged (unreleased). Reading the film simulation from maker notes
    ([#1209](https://github.com/storytold/lightcraft/pull/1209), `177a2fb`) was
    released in v0.24.0;
    [#3330](https://github.com/storytold/lightcraft/pull/3330) was closed as
    overlapping with it.
  - AI denoise for X-Trans sensors, currently refused
    ([#1760](https://github.com/storytold/lightcraft/issues/1760)):
    [#1828](https://github.com/storytold/lightcraft/pull/1828) or
    [#2355](https://github.com/storytold/lightcraft/pull/2355).
  - Kelvin white balance: without color matrices, the X100VI only exposes a
    relative slider
    ([#730](https://github.com/storytold/lightcraft/issues/730));
    [#2527](https://github.com/storytold/lightcraft/pull/2527) (`178a254`)
    reads it from the RAF's neutral multipliers, released in v0.23.0.
- **Status:** Kelvin white balance (v0.23.0) and maker-note film simulation
  reading (v0.24.0) released (not yet in nixpkgs); X-T4/X-T5 film simulations
  merged (unreleased); the rest open.
- **Drop when:** remove each bullet once nixpkgs ships a release containing it
  (verify via
  `nix eval --raw .#nixosConfigurations.renoir.pkgs.lightcraft.version` and
  `gh api repos/storytold/lightcraft/compare/SHA...vX.Y.Z --jq .status`);
  remove this entry once none remain or if `renoir` drops `lightcraft`.

### Lumo Desktop is not in nixpkgs

- **Workaround:** `renoir` builds Proton's Lumo Desktop from source with
  [`nix/hosts/renoir/proton-lumo/`](../../nix/hosts/renoir/proton-lumo/), a
  copy of the PR's `package.nix` and `disable-updater.patch` at `7761633`,
  without its NixOS test and update script. Bump it by hand, since the in-app
  updater is patched out.
- **Upstream:**
  [NixOS/nixpkgs#589916](https://github.com/NixOS/nixpkgs/pull/589916)
  (`proton-lumo: init at 0.5.11`); package request
  [numtide/llm-agents.nix#12987](https://github.com/numtide/llm-agents.nix/issues/12987).
- **Status:** open.
- **Drop when:**
  `nix eval --raw .#nixosConfigurations.renoir.pkgs.proton-lumo.version`
  succeeds, or llm-agents ships `proton-lumo`; then replace the `callPackage`
  in
  [`nix/hosts/renoir/configuration.nix`](../../nix/hosts/renoir/configuration.nix)
  with `proton-lumo` (or `llmAgents = [ "proton-lumo" ]` in
  [`users/fredrik.nix`](../../nix/hosts/renoir/users/fredrik.nix)) and delete
  the directory.

### Neovim aborts when a window in a background tab is changed

- **Workaround:** `fix_cursorline` override in
  [`sidekick.lua`](../../stow/shared/.config/nvim-fredrik/plugin/sidekick.lua),
  which skips sidekick's window when it is in a background tab. Without it,
  opening a tab from lazygit or codediff crashes Neovim while a sidekick CLI is
  open.
- **Upstream:**
  [neovim#43432](https://github.com/neovim/neovim/issues/43432), closed by PR
  [neovim#43697](https://github.com/neovim/neovim/pull/43697) (`022726f`).
- **Status:** merged (unreleased); latest release is v0.13.0. Milestoned for
  0.13.1 (auto-backport to `release-0.13` failed to cherry-pick cleanly).
- **Drop when:** every host runs Neovim 0.13.1 (or a nightly containing
  `022726f`), and the script in the issue exits with 0; then remove the
  `fix_cursorline` override in `sidekick.lua`.

### Ghostty's background blur overloads an integrated GPU at 4K

- **Symptom:** With `background-blur` on, each redraw costs Ghostty 1.4.0 about
  three times as much GPU time. On `renoir` at 4K, a spinner alone takes the GPU
  to 82%, and the pointer and typing lag.
- **Workaround:** `background-blur = false` in
  [`config-linux`](../../stow/platform/Linux/.config/ghostty/config-linux), and
  `blur false` for Ghostty in `renoir`'s
  [`host.kdl`](../../stow/host/renoir/.config/niri/host.kdl), since niri's own
  blur adds to the load.
- **Upstream:**
  [ghostty discussion #15370](https://github.com/ghostty-org/ghostty/discussions/15370);
  its author has an unsubmitted patch that uses `GtkGraphicsOffload`.
- **Status:** open.
- **Drop when:** a Ghostty release makes blur cheap enough that `renoir` stays
  smooth at 4K while an agent is working.

## Limitations

- `qmlls` hover (`K`) is empty: it only displays Qt docs passed via `qmlls -d`,
  which nixpkgs' Qt does not ship, and Quickshell ships none. Go-to-definition
  stops at the `import` statement for functions in imported JS files and finds
  nothing for Quickshell's C++ types.
