{
  config,
  lib,
  pkgs,
  ...
}:
{
  imports = [
    ../../shared/system/linux-desktop.nix
    ../../../kaizen/nix
    ../../../kaizen/nix/plugins/calendar
    ../../../kaizen/nix/plugins/sync
    ../../shared/system/thinkpad.nix
    ./syncthing.nix
  ]
  # Work-only config from the private submodule; an uninitialised submodule
  # is an empty directory, so public clones and CI evaluate without it.
  ++ lib.optional (builtins.pathExists ./einride/default.nix) ./einride/default.nix;

  # The trees stow.sh links here; their plugins are checked at build.
  kaizen.configTrees = [
    ../../../stow/host/wily
  ]
  ++ lib.optional (builtins.pathExists ./einride/stow) ./einride/stow;

  system.stateVersion = "26.05";

  networking.hostName = "wily";
  nixpkgs.hostPlatform = "x86_64-linux";
  nixpkgs.config.allowUnfree = true;
  # Lunar Lake Intel Wi-Fi and Xe2 firmware blobs.
  hardware.enableRedistributableFirmware = true;
  # VA-API for gpu-screen-recorder and mpv; Mesa ships none for Intel.
  hardware.graphics.extraPackages = [ pkgs.intel-media-driver ];
  # VA-API decode is on by default; encode (video calls) needs AcceleratedVideoEncoder.
  host.chromiumFeatures = [ "AcceleratedVideoEncoder" ];

  # Unset so timedated owns /etc/localtime and `timedatectl set-timezone`
  # persists across rebuilds; this laptop travels. UTC until first set.
  time.timeZone = null;

  boot.loader.systemd-boot.enable = true;
  boot.loader.systemd-boot.configurationLimit = 20;
  boot.loader.efi.canTouchEfiVariables = true;

  # Encrypted swap; the installer keeps it out of hardware-configuration.nix.
  boot.initrd.luks.devices."luks-2bc8d428-9495-4fd8-aaba-9208e0bbaf0f".device =
    "/dev/disk/by-uuid/2bc8d428-9495-4fd8-aaba-9208e0bbaf0f";

  # Bluetooth devices with BlueZ WakeAllowed can wake from suspend. The HHKB
  # reconnects right after suspend, waking it at once, so its WakeAllowed is
  # set false in BlueZ; the MX mouse wakes on click.
  services.udev.extraRules = ''
    ACTION=="add|bind", SUBSYSTEM=="pci", DRIVER=="btintel_pcie", ATTR{power/wakeup}="enabled"
  '';

  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 7d";
  };
  nix.optimise.automatic = true;

  host.users = {
    fredrik = {
      isAdmin = true;
      shell = "zsh";
      homeConfig = ./users/fredrik.nix;
      groups = [
        "networkmanager"
        "docker"
      ];
      sshKeys = [
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIIutqzZ2V93KOXtPpkdVSxCJwnjhNf/jENvBayDDhAP2"
      ];
    };
  };

  networking.firewall.allowedTCPPorts = [ 22 ];

  # Daemon for testcontainers.
  virtualisation.docker.enable = true;

  services.openssh = {
    enable = true;
    settings = {
      PermitRootLogin = "no";
      PasswordAuthentication = true;
      PubkeyAuthentication = true;
      KbdInteractiveAuthentication = false;
    };
  };

  # Work-issued machine: 1Password holds the work vaults and serves SSH keys.
  programs._1password.enable = true;
  programs._1password-gui = {
    enable = true;
    polkitPolicyOwners = [ "fredrik" ];
  };

  # 1Password's SSH agent (Settings → Developer → Use the SSH agent); the
  # socket exists only while the app runs.
  environment.sessionVariables.SSH_AUTH_SOCK = "$HOME/.1password/agent.sock";

  # Host-only Flatpak apps; shared ones live in nix/shared/system/linux-desktop.nix.
  services.flatpak.packages = [ ];

  # Host-only system packages; shared ones live in nix/shared/system/.
  environment.systemPackages = [
    # Starts to the tray, so the SSH agent is up from login.
    (pkgs.makeAutostartItem {
      name = "com.onepassword.OnePassword";
      package = config.programs._1password-gui.package;
      appendExtraArgs = [ "--silent" ];
    })
  ];
}
