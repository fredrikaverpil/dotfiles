# Syncs the personal Obsidian vault with rpi5-homelab, the hub, over
# Tailscale. No discovery or relays; renoir dials the homelab by its Tailscale
# name. 22000 stays closed in the firewall. The GUI listens on localhost only.
#
# The key pair in ~/.config/syncthing was made with `syncthing generate`, so
# the device ID is known before the first start.
{ ... }:
{
  services.syncthing = {
    enable = true;
    user = "fredrik";
    group = "users";
    dataDir = "/home/fredrik";
    settings = {
      options = {
        listenAddresses = [ "tcp://:22000" ];
        globalAnnounceEnabled = false;
        localAnnounceEnabled = false;
        relaysEnabled = false;
        natEnabled = false;
        urAccepted = -1;
        crashReportingEnabled = false;
      };
      devices.rpi5-homelab = {
        id = "6CKAAR2-GLVRYV6-U3JQWWU-CROLGAM-2RAF7YF-W6ZS474-FH3EP4M-FKIYTQD";
        addresses = [ "tcp://rpi5-homelab:22000" ];
      };
      folders.personal = {
        path = "/home/fredrik/Documents/Obsidian/personal";
        devices = [ "rpi5-homelab" ];
        # Kept in step with the excludes of wily's manual rclone bisync.
        ignorePatterns = [
          ".obsidian/workspace*.json"
          ".rumdl_cache"
          "/scratchpad.md"
        ];
      };
    };
  };
}
