{ pkgs, channels, ... }:
let
  unstable = channels.unstable.legacyPackages.${pkgs.stdenv.hostPlatform.system};

  # The shell's emoji data, found as share/kaizen/emoji.json in the XDG data dirs.
  emoji =
    pkgs.runCommand "kaizen-emoji"
      {
        nativeBuildInputs = [ pkgs.jq ];
        names = "${pkgs.unicode-emoji}/share/unicode/emoji/emoji-test.txt";
        shortcodes = pkgs.fetchurl {
          url = "https://raw.githubusercontent.com/iamcal/emoji-data/v16.0.0/emoji.json";
          hash = "sha256-HWAuZb6Idyv4zDaM4WuFXXGe7duv4SjUcbgCA/SU0p8=";
        };
      }
      ''
        mkdir -p $out/share/kaizen
        bash ${../stow/.local/libexec/kaizen/internal/emoji} "$names" "$shortcodes" > $out/share/kaizen/emoji.json
      '';

  # qtimageformats supplies Quickshell's WebP decoder.
  quickshell = pkgs.symlinkJoin {
    inherit (pkgs.quickshell) name meta;
    paths = [ pkgs.quickshell ];
    nativeBuildInputs = [ pkgs.makeWrapper ];
    postBuild = ''
      for bin in $out/bin/*; do
        wrapProgram "$bin" --prefix QT_PLUGIN_PATH : ${pkgs.qt6.qtimageformats}/lib/qt-6/plugins
      done
    '';
  };
in
# The kaizen session every kaizen host shares: niri or umbriel under UWSM, portals, PAM,
# the services the shell reads, and the packages and data its shell, binds,
# scripts and units run. Units, scripts, compositor config, session variables,
# QML and notification rules live in kaizen/stow/.
{
  imports = [
    ./fonts.nix
    ./requires.nix
  ];

  config = {
    nixpkgs.overlays = [
      (_final: prev: {
        quickshell = prev.quickshell.overrideAttrs (old: {
          patches = (old.patches or [ ]) ++ [
            # NOTE: Quickshell sets the app ID (Qt's desktop file name) after constructing the
            # app, so Qt queues its host portal registration. The gtk3 platform theme reads the
            # portal's settings first, which ties the connection to no app ID, and
            # xdg-desktop-portal then refuses the registration: "Connection already associated
            # with an application ID", logged at every start of the shell and of dcal's UI. The
            # patch sets it before.
            # TODO: drop once a Quickshell release sets the app ID before constructing the app.
            # https://github.com/quickshell-mirror/quickshell/issues/1293
            ./quickshell-desktop-file-name.patch

            # NOTE: Quickshell logs a failed Get of an optional D-Bus property at debug level
            # only for InvalidArgs. Chromium's StatusNotifierItem (Electron apps: Slack, gitify)
            # lacks IconName and IconThemePath and answers their Get with Failed, which
            # Quickshell logs as a warning on every icon change. The patch treats Failed as
            # InvalidArgs.
            # TODO: drop once a Quickshell release handles it.
            # https://github.com/quickshell-mirror/quickshell/issues/862
            ./quickshell-optional-property-failed.patch

            # NOTE: WlSessionLock checks isLocked() after releasing the lock, so it emits no
            # lockStateChanged on unlock and `locked` stays true in QML: a lock the compositor
            # ends leaves the lock service stuck as locked. The patch checks it before.
            # TODO: drop once a Quickshell release emits it.
            # https://github.com/quickshell-mirror/quickshell/issues/1230
            # https://github.com/quickshell-mirror/quickshell/pull/1289
            ./quickshell-session-lock-unlock.patch
          ];
        });
      })
    ];

    # `niri --session` or umbriel under UWSM, started with `kaizen run` from the console.
    programs.uwsm.enable = true;

    # Session defaults, GNOME (screencast) and GTK portals, gnome-keyring as Secret Service,
    # and Nautilus as the GNOME portal's file chooser (useNautilus defaults on).
    # Its niri.service, session file and swaylock PAM go unused under UWSM.
    # gnome-keyring is unlocked by the login PAM stack; fingerprint login cannot unlock it.
    programs.niri.enable = true;
    # niri's module leaves Xwayland off; xwayland-satellite runs the Xwayland binary.
    programs.xwayland.enable = true;

    # umbriel's session units, and its portal (Screencast, Screenshot) ahead of GTK's
    # under umbriel. Its start-umbriel and session file go unused under UWSM.
    # From unstable on every host, so all hosts run the build umbriel/kaizen.toml targets.
    programs.umbriel = {
      enable = true;
      package = unstable.umbriel;
      portalPackage = unstable.xdg-desktop-portal-umbriel;
    };
    # gnome-keyring's Secret portal, as niri's portal config names it. This file
    # shadows the portal package's umbriel-portals.conf, so it repeats its default.
    xdg.portal.config.umbriel = {
      default = [
        "umbriel"
        "gtk"
      ];
      "org.freedesktop.impl.portal.Secret" = [ "gnome-keyring" ];
    };

    # uwsm-app launches Terminal=true entries through xdg-terminal-exec.
    xdg.terminal-exec.enable = true;
    xdg.terminal-exec.settings.default = [ "com.mitchellh.ghostty.desktop" ];

    # The setcap wrapper lets monitor capture skip the portal dialog.
    programs.gpu-screen-recorder.enable = true;

    services.pipewire = {
      enable = true;
      alsa.enable = true;
      pulse.enable = true;
    };

    security.rtkit.enable = true;

    # The shell's battery service reads UPower and power-profiles-daemon over D-Bus.
    # power-profiles-daemon conflicts with TLP; keep TLP disabled.
    services.upower.enable = true;
    services.power-profiles-daemon.enable = true;

    # BlueZ does not persist Powered; the shell's panel only toggles power and
    # connects paired devices, pairing belongs to bluetui.
    hardware.bluetooth = {
      enable = true;
      powerOnBoot = true;
    };

    # The shell's network service and panel drive NetworkManager through nmcli.
    networking.networkmanager.enable = true;

    # BIOS and device firmware from LVFS. Updates reboot, so the user runs them:
    #
    #   fwupdmgr refresh --force               # stale metadata reports "no updates"
    #   fwupdmgr get-updates                   # lists each device's "Device ID"
    #   cat /sys/class/power_supply/AC/online  # must print 1
    #   fwupdmgr update <device-id>
    #
    # A BIOS update needs AC power and reboots into a UEFI capsule flash staged on
    # the ESP (/boot); keep room there. It can reset EFI settings. Afterwards,
    # confirm /sys/class/dmi/id/bios_version and recheck
    # `journalctl -b -k -p warning`. The Secure Boot databases (KEK, db, dbx) are
    # unused while Secure Boot is disabled, but applying them is harmless: the dbx
    # update refuses when it would revoke a binary on the ESP. Update only the
    # device you need, by ID.
    services.fwupd.enable = true;

    # polkit.enable does not install the setuid pkexec wrapper.
    security.polkit.enablePkexecWrapper = true;

    # PAM service for the Quickshell lock screen (modules/lock/Service.qml).
    # The lock screen starts PAM only after a password is submitted, so fprintd in
    # this stack would block typing; fingerprint unlock needs a separate PamContext.
    environment.etc."pam.d/kaizen-lock".text = ''
      auth include login
    '';

    # Marks a kaizen host; stow.sh runs `kaizen link` where it exists.
    environment.etc.kaizen.text = "";

    # Activation can run `kaizen link`; a rebuild deletes an agent-built
    # ~/.local/bin/kaizen.
    home-manager.sharedModules = [ ./home.nix ];

    # The system profile links only these dirs; the shell finds its emoji data
    # in share/kaizen.
    environment.pathsToLink = [ "/share/kaizen" ];

    environment.systemPackages = with pkgs; [
      # Units, binds, QML and people run it; ~/.local/bin/kaizen overrides it.
      (callPackage ./package.nix { })
      # niri spawns it on demand and exports DISPLAY for X11 apps.
      xwayland-satellite
      # The wrapper above (let outranks with); the shell's unit finds it on PATH.
      quickshell
      # niri's terminal binds and xdg-terminal-exec open it.
      ghostty
      # Nightlight: drives zwlr_gamma_control_v1, so it is compositor-agnostic.
      wl-gammarelay-rs
      libnotify
      sound-theme-freedesktop
      kdePackages.kconfig
      gnome-themes-extra
      # Cursor theme for niri, GTK and Qt; without one niri draws a fixed 64px fallback.
      bibata-cursors
      iproute2
      iputils
      bluetui
      emoji
      grim
      imagemagick # Wallpaper thumbnails.
      jq # The clipboard watcher's JSON encoding.
      git # `kaizen dev` resolves a worktree by name.
      mpv
      # nm-connection-editor edits wired, static-IP and other connection settings;
      # the network panel launches it. nm-applet runs via XDG autostart for its tray menu.
      networkmanagerapplet
      # pwvucontrol sets per-app volumes and device profiles; the audio
      # panel launches it.
      pwvucontrol
      # Annotates screenshots from the notification's Edit action.
      satty
      # The colour picker's point selection on umbriel.
      slurp
      wl-clipboard
      # Neither compositor mirrors outputs; the mirror service runs it fullscreen on the target.
      wl-mirror
      # Arranges outputs over wlr-output-management; the display panel launches it.
      wdisplays
      wtype # `kaizen keys` presses keys with it.
      wayland-utils # `kaizen doctor` lists the compositor's protocols with wayland-info.
    ];
  };
}
