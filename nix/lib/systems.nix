{ inputs, ... }:
let
  nixosChannels = {
    stable = inputs.nixos-stable;
    unstable = inputs.nixos-unstable;
  };
  darwinChannels = {
    stable = inputs.nixpkgs-stable;
    unstable = inputs.nixpkgs-unstable;
  };
in
{
  mkDarwin =
    {
      configPath,
      nix-darwin,
      home-manager,
    }:
    nix-darwin.lib.darwinSystem {
      specialArgs = {
        inherit inputs;
        channels = darwinChannels;
      };
      modules = [
        { nixpkgs.overlays = [ (import ../shared/overlays) ]; }
        home-manager.darwinModules.home-manager
        ./users.nix
        ../shared/system/darwin.nix
        ../shared/system/common.nix
        configPath
      ];
    };

  # Standard NixOS systems (x86_64, regular ARM, etc.).
  # Set `nixpkgs.hostPlatform` in the host's configuration.nix.
  mkNixos =
    {
      configPath,
      nixpkgs,
      home-manager,
    }:
    nixpkgs.lib.nixosSystem {
      specialArgs = {
        inherit inputs;
        channels = nixosChannels;
      };
      modules = [
        { nixpkgs.overlays = [ (import ../shared/overlays) ]; }
        home-manager.nixosModules.home-manager
        ./users.nix
        ../shared/system/common.nix
        ../shared/system/linux.nix
        configPath
      ]
      ++ (
        if builtins.pathExists (builtins.dirOf configPath + "/hardware-configuration.nix") then
          [ (builtins.dirOf configPath + "/hardware-configuration.nix") ]
        else
          [ ]
      );
    };

  # Raspberry Pi NixOS systems anchored to nixos-raspberrypi's pinned nixpkgs.
  mkRpiNixos =
    {
      configPath,
      nixos-raspberrypi,
      home-manager,
    }:
    nixos-raspberrypi.lib.nixosSystemFull {
      specialArgs = {
        inherit inputs nixos-raspberrypi;
        channels = nixosChannels;
      };
      modules = [
        { nixpkgs.overlays = [ (import ../shared/overlays) ]; }
        inputs.disko.nixosModules.disko
        home-manager.nixosModules.home-manager
        ./users.nix
        ../shared/system/common.nix
        ../shared/system/linux.nix
        configPath
      ]
      ++ (
        if builtins.pathExists (builtins.dirOf configPath + "/hardware-configuration.nix") then
          [ (builtins.dirOf configPath + "/hardware-configuration.nix") ]
        else
          [ ]
      );
    };
}
