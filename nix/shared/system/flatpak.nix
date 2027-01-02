# Flatpak apps managed declaratively via gmodena/nix-flatpak.
#
# Declarations merge across config levels (linux-desktop.nix, host).
# Flatpak is only enabled on hosts whose merged package list is non-empty.
{
  config,
  lib,
  inputs,
  ...
}:
{
  imports = [
    inputs.nix-flatpak.nixosModules.nix-flatpak
  ];

  services.flatpak = {
    enable = lib.mkDefault (config.services.flatpak.packages != [ ]);

    # Declared explicitly so host-level remotes merge with flathub instead of
    # replacing nix-flatpak's option default (needed for Freedesktop/Mesa runtimes).
    remotes = [
      {
        name = "flathub";
        location = "https://dl.flathub.org/repo/flathub.flatpakrepo";
      }
    ];
  };
}
