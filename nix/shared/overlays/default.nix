# Combines all overlays into a single overlay function
{ inputs }:
final: prev: {
  # NOTE: Chromium and Electron pick their secret store from XDG_CURRENT_DESKTOP and do not
  # recognise niri. They fall back to basic_text: a hardcoded key, and apps using safeStorage
  # (Claude Desktop, Signal, ente, ...) do not persist logins or secrets. Forcing
  # gnome-libsecret uses gnome-keyring instead. Adding GNOME to XDG_CURRENT_DESKTOP would
  # also work, but stops autostart entries with NotShowIn=GNOME (nm-applet, print-applet).
  # Removing the flag from an app that has migrated its secrets locks it out of them.
  # TODO: drop once Chromium/Electron detect niri or use Secret Service when present.
  # https://github.com/electron/electron/issues/39789
  # https://github.com/microsoft/vscode/issues/187338
  # https://github.com/microsoft/vscode/issues/285777
  # https://chromium.googlesource.com/chromium/src/+/main/docs/linux/password_storage.md
  withGnomeLibsecret =
    pkg:
    final.symlinkJoin {
      inherit (pkg) name;
      paths = [ pkg ];
      nativeBuildInputs = [ final.makeWrapper ];
      postBuild = ''
        for f in $out/bin/*; do
          wrapProgram "$f" --add-flags --password-store=gnome-libsecret
        done
        # Desktop entries may exec the unwrapped store path.
        shopt -s nullglob
        for f in $out/share/applications/*.desktop; do
          grep -q ${pkg} "$f" || continue
          cp --remove-destination "$(readlink -f "$f")" "$f"
          substituteInPlace "$f" --replace-quiet ${pkg} $out
        done
      '';
    };

  diffbandit = final.rustPlatform.buildRustPackage {
    pname = "diffbandit";
    version = inputs.diffbandit.shortRev or "dev";
    src = inputs.diffbandit;
    cargoLock.lockFile = "${inputs.diffbandit}/Cargo.lock";
    cargoBuildFlags = [
      "-p"
      "diffbandit"
    ];
    cargoTestFlags = [
      "-p"
      "diffbandit"
    ];
    nativeCheckInputs = [ final.git ];
    # These two tests assume a live .git checkout / ambient environment unavailable in the Nix sandbox.
    checkFlags = [
      "--skip=app::tests::log_pagination_scroll_filter_and_drift_reread"
      "--skip=app::tests::pr_browser_review_scopes_threads_ci_logs_and_atomic_submit"
    ];
    meta = {
      description = "Standalone terminal diff, 3-way merge, and Git / Jujutsu workbench";
      homepage = "https://github.com/CoreyKaylor/diffbandit";
      license = final.lib.licenses.asl20;
      mainProgram = "diffbandit";
    };
  };
}
# Add other overlays here as needed by merging their results
# // (import ./other-overlay.nix final prev)
