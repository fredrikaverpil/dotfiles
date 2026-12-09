{ pkgs, ... }:
{
  imports = [
    ../../../shared/home/linux.nix
    ../../../shared/home/linux-desktop.nix
  ];

  home.stateVersion = "26.05";

  # Host-only user packages; shared ones live in nix/shared/home/.
  home.packages = with pkgs; [
    neovim-0_13
  ];

  llmAgents = [
    "antigravity-cli"
    "antigravity-hub"
  ];

  home.file = { };

  programs = { };
}
