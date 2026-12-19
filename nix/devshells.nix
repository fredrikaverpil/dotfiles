{ inputs }:
let
  mkDevShell =
    {
      stable,
      unstable,
    }:
    let
      channels = {
        inherit stable unstable;
      };
    in
    {
      # Shared Neovim toolchain (nix/shared/toolchain.nix) for use outside
      # Neovim, e.g. `nix develop ~/.dotfiles#dev -c <cmd>`.
      dev = unstable.mkShell {
        packages = import ./shared/toolchain.nix channels;
        # A project's mise.toml overrides come ahead, as in Neovim.
        shellHook = ''
          export PATH="$HOME/.local/share/mise/shims:$PATH"
        '';
      };

      # Entered by direnv (.envrc) for work on this repo itself: the QML
      # tooling for the hosts' Quickshell trees, which does not belong
      # in the toolchain every Neovim carries. Neovim inherits the env
      # when launched from a shell in this directory.
      default =
        let
          pkgs = unstable;
          # Linux-only. Never built on Darwin: the x86_64-linux path
          # substitutes from cache.nixos.org, and only lib/qt-6/qml
          # (.qmltypes) is used here. Same nixpkgs as renoir, so the
          # same types the ThinkPad runs; without the overlay's patches,
          # which change no type.
          quickshell = inputs.nixos-unstable.legacyPackages.x86_64-linux.quickshell;
          # TODO: drop once the pinned Quickshell includes 2b4501a, then
          # use ${quickshell}/lib/qt-6/qml (kaizen/docs/issues.md ›
          # Placeholder types in the qmltypes on Qt 6.12). Text only, built
          # by the host's pkgs, so no Quickshell rebuild on any platform.
          quickshellQml = pkgs.runCommand "quickshell-qml-${quickshell.version}" { } ''
            cp -r --no-preserve=mode ${quickshell}/lib/qt-6/qml $out
            ${pkgs.python3.interpreter} ${../kaizen/nix/quickshell-qmltypes.py} $out
          '';
          # Every kaizen host runs the one tree in kaizen/stow/; a host's
          # plugins add theirs under .config/kaizen/ in its Stow trees:
          # stow/host/<host>/ and a private submodule's
          # nix/hosts/<host>/<submodule>/stow/. hostPlugins lists their
          # directories; an absent submodule adds none.
          task =
            name: text:
            pkgs.writeShellScriptBin name ''
              set -e
              shopt -s nullglob
              root=$(git rev-parse --show-toplevel)
              hostPlugins=("$root"/stow/host/*/.config/kaizen/plugins/*/ "$root"/nix/hosts/*/*/stow/.config/kaizen/plugins/*/)
              cd "$root/kaizen/stow/.config/quickshell/kaizen"
              ${text}
            '';
        in
        pkgs.mkShell {
          packages = [
            pkgs.go_1_27 # kaizen/cli/, as package.nix builds it
            pkgs.qt6.qtdeclarative # qmlls, qmllint, qmlformat, qmltestrunner
            # Plugins import qs.Ui, which Quickshell maps to the tree's Ui/;
            # qmllint finds it through a qs/Ui link on -I. Absolute paths:
            # given a relative one, qmllint 6.12 misses a singleton its
            # own qmldir declares.
            (task "qml-lint" ''
              imports=$(mktemp -d)
              trap 'rm -rf "$imports"' EXIT
              mkdir "$imports/qs"
              ln -s "$PWD/Ui" "$imports/qs/Ui"
              qmllint -E -I "$imports" -W 0 $(find "$PWD" "''${hostPlugins[@]}" -name '*.qml')
            '')
            # Tool defaults; prettier's match conform's flags for JS.
            (task "qml-format" ''
              qmlformat -i $(find . "''${hostPlugins[@]}" -name '*.qml')
              # Prettier cannot parse QML's `.pragma`/`.import` JS.
              prettier --log-level warn --write $(grep -LE '^\.(pragma|import)' $(find . "''${hostPlugins[@]}" -name '*.js'))
            '')
            pkgs.prettier
            (task "qml-test" ''
              # QML_XHR_ALLOW_FILE_READ: tst_Compositors.qml reads the
              # compositor configs.
              export QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME= QML_XHR_ALLOW_FILE_READ=1
              qmltestrunner -input tests
              qmltestrunner -input plugins
              for dir in "''${hostPlugins[@]}"; do
                tests=("$dir"tst_*.qml)
                if ((''${#tests[@]} > 0)); then qmltestrunner -input "$dir"; fi
              done
            '')
            (task "requires-check" "tests/requires_test.sh")
            pkgs.lua
          ]
          ++ pkgs.lib.optionals pkgs.stdenv.hostPlatform.isLinux [
            pkgs.niri
            pkgs.umbriel
            pkgs.jq
            pkgs.wtype
            pkgs.wlrctl
            (task "compositor-test" "tests/config_test.sh")
            (task "shell-smoke" "tests/shell_smoke.sh \"$@\"")
            (task "shell-perf" "tests/shell_perf.sh \"$@\"")
          ];
          # qmlls/qmllint/qmltestrunner take import paths from argv or
          # env only (`-E` reads this); .qmlls.ini has no key for them.
          QML_IMPORT_PATH = "${quickshellQml}:${pkgs.qt6.qtdeclarative}/lib/qt-6/qml";
        };
    };
in
{
  x86_64-linux = mkDevShell {
    stable = inputs.nixos-stable.legacyPackages.x86_64-linux;
    unstable = inputs.nixos-unstable.legacyPackages.x86_64-linux;
  };
  aarch64-linux = mkDevShell {
    stable = inputs.nixos-stable.legacyPackages.aarch64-linux;
    unstable = inputs.nixos-unstable.legacyPackages.aarch64-linux;
  };
  aarch64-darwin = mkDevShell {
    stable = inputs.nixpkgs-darwin-stable.legacyPackages.aarch64-darwin;
    unstable = inputs.nixpkgs-darwin-unstable.legacyPackages.aarch64-darwin;
  };
}
