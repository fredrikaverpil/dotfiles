{ pkgs, ... }:
# folder-sync: one-way rclone sync of the work Obsidian vault to Google Drive.
# Its units and plugin live in kaizen/stow/; a host enables it with
# ~/.config/kaizen/plugins/sync.jsonc.
let
  folder-sync = pkgs.writeShellApplication {
    name = "folder-sync";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.jq
      pkgs.rclone
    ];
    text = builtins.readFile ./folder-sync.sh;
  };
in
{
  environment.systemPackages = [ folder-sync ];
}
