{ pkgs, ... }:
# notes-backup: one-way rclone sync of the work Obsidian vault to Google Drive.
# Its units and plugin live in kaizen/stow/; a host enables it with
# ~/.config/kaizen/plugins/notes-backup.jsonc.
let
  notes-backup = pkgs.writeShellApplication {
    name = "notes-backup";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.jq
      pkgs.rclone
    ];
    text = builtins.readFile ./notes-backup.sh;
  };
in
{
  environment.systemPackages = [ notes-backup ];
}
