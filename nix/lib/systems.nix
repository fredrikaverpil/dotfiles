{ inputs, ... }:
{
  mkDarwin =
    {
      configPath,
      nix-darwin,
      home-manager,
      channels,
    }:
    nix-darwin.lib.darwinSystem {
      specialArgs = {
        inherit inputs channels;
      };
      modules = [
        { nixpkgs.overlays = [ (import ../shared/overlays { inherit inputs; }) ]; }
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
      channels,
    }:
    nixpkgs.lib.nixosSystem {
      specialArgs = {
        inherit inputs channels;
      };
      modules = [
        { nixpkgs.overlays = [ (import ../shared/overlays { inherit inputs; }) ]; }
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
      disko,
      channels,
    }:
    nixos-raspberrypi.lib.nixosSystemFull {
      specialArgs = {
        inherit inputs nixos-raspberrypi channels;
      };
      modules = [
        { nixpkgs.overlays = [ (import ../shared/overlays { inherit inputs; }) ]; }
        disko.nixosModules.disko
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
