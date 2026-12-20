# Syncs the personal Obsidian vault with rpi5-homelab, the hub, over
# Tailscale. plumbus dials the homelab by its Tailscale name and listens on
# loopback only. The GUI listens on localhost only. The vault stays in
# Obsidian's iCloud folder, which also syncs it to the iPhone.
{ config, ... }:
let
  shared = import ../../shared/syncthing.nix;
in
{
  services.syncthing = {
    enable = true;
    settings = {
      inherit (shared) options;
      devices.rpi5-homelab = {
        id = shared.ids.rpi5-homelab;
        addresses = [ "tcp://rpi5-homelab:22000" ];
      };
      folders.personal = {
        path = "${config.home.homeDirectory}/Library/Mobile Documents/iCloud~md~obsidian/Documents/personal";
        devices = [ "rpi5-homelab" ];
        inherit (shared.vault) ignorePatterns;
      };
    };
  };
}
