# Syncthing hub for the personal Obsidian vault. renoir dials in over
# Tailscale; 22000 stays closed on the LAN, and tailscale+ is trusted. No
# discovery or relays. The GUI listens on localhost only.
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
      # No address: renoir dials in.
      devices.renoir.id = "XTOSXCW-A74CMWW-TJEAC25-M565ROD-6YTXVD6-ZI5O3IT-SJVXLZY-O7B3IA2";
      folders.personal = {
        path = "/home/fredrik/Documents/Obsidian/personal";
        devices = [ "renoir" ];
        # Kept in step with the excludes of wily's manual rclone bisync.
        ignorePatterns = [
          ".obsidian/workspace*.json"
          ".rumdl_cache"
          "/scratchpad.md"
        ];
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
