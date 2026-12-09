# Combines all overlays into a single overlay function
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

  # Neovim 0.13.0, ahead of nixpkgs. Parsers follow cmake.deps/deps.txt at the tag.
  # TODO: drop once nixpkgs ships neovim 0.13.0; see kaizen/docs/issues.md.
  neovim-0_13 = final.wrapNeovim (
    (prev.neovim-unwrapped.override {
      treesitter-parsers = {
        c.src = final.fetchurl {
          url = "https://github.com/tree-sitter-grammars/tree-sitter-c/archive/v0.24.3.tar.gz";
          hash = "sha256:5dfc26299754bfec28fc91db880a16b32c67be28eef728222978b5ae923a00f7";
        };
        diff.src = final.fetchurl {
          url = "https://github.com/tree-sitter-grammars/tree-sitter-diff/archive/v0.2.0.tar.gz";
          hash = "sha256:6092f7fd11e186d96d3c130fdbe8d03cfc426ee9cc62cf4a2112571b1b0372e6";
        };
        lua.src = final.fetchurl {
          url = "https://github.com/tree-sitter-grammars/tree-sitter-lua/archive/v0.5.0.tar.gz";
          hash = "sha256:cf01b93f4b61b96a6d27942cf28eeda4cbce7d503c3bef773a8930b3d778a2d9";
        };
        vim.src = final.fetchurl {
          url = "https://github.com/tree-sitter-grammars/tree-sitter-vim/archive/v0.8.1.tar.gz";
          hash = "sha256:93cafb9a0269420362454ace725a118ff1c3e08dcdfdc228aa86334b54d53c2a";
        };
        vimdoc.src = final.fetchurl {
          url = "https://github.com/neovim/tree-sitter-vimdoc/archive/v4.3.0.tar.gz";
          hash = "sha256:4c46119abf86fcb29bc66878eb9a37666a936589769bea2b76308cd2119dfaf5";
        };
        query.src = final.fetchurl {
          url = "https://github.com/tree-sitter-grammars/tree-sitter-query/archive/v0.8.0.tar.gz";
          hash = "sha256:c2b23b9a54cffcc999ded4a5d3949daf338bebb7945dece229f832332e6e6a7d";
        };
        markdown.src = final.fetchurl {
          url = "https://github.com/tree-sitter-grammars/tree-sitter-markdown/archive/v0.5.4.tar.gz";
          hash = "sha256:481ce2c1cce7b1130bc8455c186052bd0fa461f1ff488666994c6a3da7fca2ac";
        };
      };
    }).overrideAttrs
      (old: {
        version = "0.13.0";
        src = final.fetchFromGitHub {
          owner = "neovim";
          repo = "neovim";
          tag = "v0.13.0";
          hash = "sha256-eV7Ur/mQdD7X5rk3MNDKn+If/b/e72tuX1P+AM25z6I=";
        };
        # wrapNeovim expects nvim.desktop.
        postInstall = (old.postInstall or "") + ''
          mv $out/share/applications/org.neovim.nvim.desktop $out/share/applications/nvim.desktop
        '';
      })
  ) { };
}
# Add other overlays here as needed by merging their results
# // (import ./other-overlay.nix final prev)
