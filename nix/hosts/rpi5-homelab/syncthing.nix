# Syncthing hub for the personal Obsidian vault. renoir and plumbus dial in
# over Tailscale, wily over the LAN (it has no Tailscale); 22000 is open on the
# LAN, and tailscale+ is trusted. Each device is accepted only from its own
# network. The GUI listens on localhost only.
{ ... }:
let
  shared = import ../../shared/syncthing.nix;
  tailnet = [
    "100.64.0.0/10"
    "fd7a:115c:a1e0::/48"
  ];
in
{
  services.syncthing = {
    enable = true;
    user = "fredrik";
    group = "users";
    dataDir = "/home/fredrik";
    settings = {
      options = shared.options // {
        listenAddresses = [ "tcp://:22000" ];
      };
      # No addresses: the laptops dial in.
      devices = {
        plumbus = {
          id = shared.ids.plumbus;
          allowedNetworks = tailnet;
        };
        renoir = {
          id = shared.ids.renoir;
          allowedNetworks = tailnet;
        };
        wily = {
          id = shared.ids.wily;
          allowedNetworks = [ "192.168.0.0/16" ];
        };
      };
      folders.personal = {
        path = "/home/fredrik/${shared.vault.path}";
        devices = [
          "plumbus"
          "renoir"
          "wily"
        ];
        inherit (shared.vault) ignorePatterns;
        # The hub keeps history; old versions thin out over a year.
        versioning = {
          type = "staggered";
          params = {
            cleanInterval = "3600";
            maxAge = "31536000";
          };
        };
      };
    };
  };
}
