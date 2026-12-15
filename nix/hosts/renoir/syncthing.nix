# Syncs the personal Obsidian vault with rpi5-homelab, the hub, over
# Tailscale. renoir dials the homelab by its Tailscale name and listens on
# loopback only. The GUI listens on localhost only.
{ ... }:
let
  shared = import ../../shared/syncthing.nix;
in
{
  services.syncthing = {
    enable = true;
    user = "fredrik";
    group = "users";
    dataDir = "/home/fredrik";
    settings = {
      inherit (shared) options;
      devices.rpi5-homelab = {
        id = shared.ids.rpi5-homelab;
        addresses = [ "tcp://rpi5-homelab:22000" ];
      };
      folders.personal = {
        path = "/home/fredrik/${shared.vault.path}";
        devices = [ "rpi5-homelab" ];
        inherit (shared.vault) ignorePatterns;
      };
    };
  };
}
