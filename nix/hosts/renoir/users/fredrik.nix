{ pkgs, inputs, ... }:
let
  unstable = inputs.nixpkgs-unstable.legacyPackages.${pkgs.stdenv.hostPlatform.system};
in
{
  imports = [
    ../../../shared/home/linux.nix
    ../../../shared/home/linux-desktop.nix
  ];

  home.stateVersion = "26.05";

  # Host-only user packages; shared ones live in nix/shared/home/.
  home.packages = with pkgs; [
    # Overridden so a release nixpkgs lacks is a version and hash bump.
    (unstable.wrapNeovim (unstable.neovim-unwrapped.overrideAttrs (old: {
      version = "0.12.6";
      src = old.src.override {
        hash = "sha256-lK1gbJyESMN3C/i8cyPFzzlJDYZHzEXugGhCwPVEbNk=";
      };
    })) { })
  ];

  llmAgents = [
    "antigravity-cli"
    "antigravity-hub"
  ];

  home.file = { };

  programs = { };
}
