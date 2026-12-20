# Syncthing settings for the personal Obsidian vault, shared by every device
# that syncs it: rpi5-homelab is the hub; the laptops dial it and accept no
# connections. Imported by each host's syncthing.nix, NixOS or home-manager.
#
# Each key pair in the Syncthing config directory was made with `syncthing
# generate`, so the device ID is known before the first start.
{
  ids = {
    rpi5-homelab = "6CKAAR2-GLVRYV6-U3JQWWU-CROLGAM-2RAF7YF-W6ZS474-FH3EP4M-FKIYTQD";
    plumbus = "4ERPMT3-6WX47I2-VPOYNB2-EJNOEK2-PGF7OWG-INNDN4Q-TWRDYTY-H5Q5NAP";
    renoir = "XTOSXCW-A74CMWW-TJEAC25-M565ROD-6YTXVD6-ZI5O3IT-SJVXLZY-O7B3IA2";
    wily = "6WHSN7P-674JBCM-WCI74KK-EWG6WU4-GRAQF3V-BDWZALP-GD7O34L-I5L4EAT";
  };

  # No discovery, relays or NAT traversal. A laptop listens on loopback only.
  options = {
    listenAddresses = [ "tcp://127.0.0.1:22000" ];
    globalAnnounceEnabled = false;
    localAnnounceEnabled = false;
    relaysEnabled = false;
    natEnabled = false;
    urAccepted = -1;
    crashReportingEnabled = false;
  };

  vault = {
    # Relative to home; plumbus keeps the vault in Obsidian's iCloud folder.
    path = "Documents/Obsidian/personal";
    ignorePatterns = [
      "(?d).DS_Store"
      ".obsidian/workspace*.json"
      "(?d).rumdl_cache"
      "/scratchpad.md"
    ];
  };
}
