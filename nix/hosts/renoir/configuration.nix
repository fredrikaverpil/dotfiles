{ pkgs, ... }:
{
  imports = [
    ../../shared/system/linux-desktop.nix
    ../../../kaizen/nix
    ../../../kaizen/nix/plugins/calendar
    ../../../kaizen/nix/plugins/sync
    ./kaizen-plugins/hello-tray
    ./syncthing.nix
    ../../shared/system/thinkpad.nix
  ];

  # The trees stow.sh links here; their plugins are checked at build.
  kaizen.configTrees = [ ../../../stow/host/renoir ];

  system.stateVersion = "26.05";

  networking.hostName = "renoir";
  nixpkgs.hostPlatform = "x86_64-linux";
  nixpkgs.config.allowUnfree = true;

  # Unset so timedated owns /etc/localtime and `timedatectl set-timezone`
  # persists across rebuilds; this laptop travels. UTC until first set.
  time.timeZone = null;

  boot.loader.systemd-boot.enable = true;
  boot.loader.systemd-boot.configurationLimit = 5;
  boot.loader.efi.canTouchEfiVariables = true;

  # Encrypted swap; the installer keeps it out of hardware-configuration.nix.
  boot.initrd.luks.devices."luks-7389e541-9360-4c4e-b4cf-13a7b66e771a".device =
    "/dev/disk/by-uuid/7389e541-9360-4c4e-b4cf-13a7b66e771a";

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

  # Docker engine and CLI.
  virtualisation.docker.enable = true;

  services.tailscale.enable = true;

  services.openssh = {
    enable = true;
    settings = {
      PermitRootLogin = "no";
      PasswordAuthentication = true;
      PubkeyAuthentication = true;
      KbdInteractiveAuthentication = false;
    };
  };

  programs.steam = {
    # Also enables 32-bit graphics; Proton versions are picked in Steam.
    enable = true;
    # steam-gamescope: Big Picture in standalone gamescope, run from a TTY.
    gamescopeSession.enable = true;
  };

  # The modules add what the plain packages lack: polkit unlock, and the setgid
  # helpers for browser and CLI integration.
  programs._1password.enable = true;
  programs._1password-gui = {
    enable = true;
    polkitPolicyOwners = [ "fredrik" ];
  };

  environment.sessionVariables = {
    # The Proton Pass app's SSH agent; the socket exists only while the app runs.
    SSH_AUTH_SOCK = "$HOME/.ssh/proton-pass-ssh-agent.sock";
    # pass-cli keeps its session key in gnome-keyring; the default kernel keyring is cleared on reboot.
    PROTON_PASS_LINUX_KEYRING = "dbus";
  };

  # Host-only Flatpak apps; shared ones live in nix/shared/system/linux-desktop.nix.
  services.flatpak = {
    remotes = [
      {
        name = "GeForceNOW";
        location = "https://international.download.nvidia.com/GFNLinux/flatpak/geforcenow.flatpakrepo";
      }
    ];
    packages = [
      {
        appId = "com.nvidia.geforcenow";
        origin = "GeForceNOW";
      }
    ];
  };

  # Host-only system packages; shared ones live in nix/shared/system/.
  environment.systemPackages = with pkgs; [
    (withGnomeLibsecret ente-desktop)
    (withGnomeLibsecret obsidian)
    (withGnomeLibsecret proton-pass)
    proton-pass-cli
    lutris # Battle.net and other non-Steam launchers.
    darktable
    lightcraft # Lags upstream; see kaizen/docs/issues.md.
  ];
}
