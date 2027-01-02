{
  description = "Fredrik's unified Nix configurations";

  # Honored only for `trusted-users` (set in the system config, not nix.conf).
  nixConfig = {
    extra-substituters = [
      "https://nixos-raspberrypi.cachix.org"
      "https://cache.numtide.com"
    ];
    extra-trusted-public-keys = [
      "nixos-raspberrypi.cachix.org-1:4iMO9LXa8BqhU+Rpg6LQKiGa2lsNh/j2oiYLNOQ5sPI="
      "niks3.numtide.com-1:DTx8wZduET09hRmMtKdQDxNNthLQETkc/yaX7M4qK0g="
    ];
  };

  inputs = {
    # NixOS
    nixos-stable.url = "github:NixOS/nixpkgs/nixos-26.11";
    nixos-unstable.url = "github:NixOS/nixpkgs/nixos-unstable";
    home-manager-nixos-stable = {
      url = "github:nix-community/home-manager/release-26.11"; # match nixos-stable
      inputs.nixpkgs.follows = "nixos-stable";
    };
    home-manager-nixos-unstable = {
      url = "github:nix-community/home-manager/master";
      inputs.nixpkgs.follows = "nixos-unstable";
    };

    # Darwin
    nixpkgs-darwin-stable.url = "github:NixOS/nixpkgs/nixpkgs-26.05-darwin";
    nixpkgs-darwin-unstable.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    nix-darwin = {
      url = "github:LnL7/nix-darwin";
      inputs.nixpkgs.follows = "nixpkgs-darwin-unstable";
    };
    home-manager-darwin-unstable = {
      url = "github:nix-community/home-manager/master";
      inputs.nixpkgs.follows = "nixpkgs-darwin-unstable";
    };

    # Raspberry Pi: everything follows nixos-raspberrypi's nixpkgs pin, which
    # must not follow another nixpkgs (its cachix only serves that pin).
    nixos-raspberrypi.url = "github:nvmd/nixos-raspberrypi/main";
    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixos-raspberrypi/nixpkgs";
    };
    home-manager-rpi = {
      url = "github:nix-community/home-manager/release-26.05"; # match the pin
      inputs.nixpkgs.follows = "nixos-raspberrypi/nixpkgs";
    };

    # Must not follow another nixpkgs (cache.numtide.com only serves its pin).
    llm-agents.url = "github:numtide/llm-agents.nix";
    zen-browser = {
      url = "github:0xc000022070/zen-browser-flake/beta";
      inputs.nixpkgs.follows = "nixos-unstable";
      inputs.home-manager.follows = "home-manager-nixos-unstable";
    };
    dux-calendar = {
      url = "github:duxlabs-dev/dux-calendar";
      inputs.nixpkgs.follows = "nixos-unstable";
    };
    nix-flatpak.url = "github:gmodena/nix-flatpak";
    diffbandit = {
      url = "github:CoreyKaylor/diffbandit";
      flake = false;
    };
  };

  outputs =
    { self, ... }@inputs:
    let
      lib = import ./nix/lib { inherit inputs; };
    in
    {
      overlays.default = import ./nix/shared/overlays { inherit inputs; };

      # `nixpkgs`/`nix-darwin`/`nixos-raspberrypi` builds the system (`pkgs`);
      # `channels` is for explicit `stable.<pkg>`/`unstable.<pkg>` picks and
      # must match devShells' per platform, so the toolchain's store paths match.
      nixosConfigurations = {
        renoir = lib.mkNixos {
          configPath = ./nix/hosts/renoir/configuration.nix;
          nixpkgs = inputs.nixos-unstable;
          home-manager = inputs.home-manager-nixos-unstable;
          channels = {
            stable = inputs.nixos-stable;
            unstable = inputs.nixos-unstable;
          };
        };
        wily = lib.mkNixos {
          configPath = ./nix/hosts/wily/configuration.nix;
          nixpkgs = inputs.nixos-stable;
          home-manager = inputs.home-manager-nixos-stable;
          channels = {
            stable = inputs.nixos-stable;
            unstable = inputs.nixos-unstable;
          };
        };
        rpi5-homelab = lib.mkRpiNixos {
          configPath = ./nix/hosts/rpi5-homelab/configuration.nix;
          nixos-raspberrypi = inputs.nixos-raspberrypi;
          home-manager = inputs.home-manager-rpi;
          disko = inputs.disko;
          channels = {
            stable = inputs.nixos-stable;
            unstable = inputs.nixos-unstable;
          };
        };
      };

      darwinConfigurations = {
        zap = lib.mkDarwin {
          configPath = ./nix/hosts/zap/configuration.nix;
          nix-darwin = inputs.nix-darwin;
          home-manager = inputs.home-manager-darwin-unstable;
          channels = {
            stable = inputs.nixpkgs-darwin-stable;
            unstable = inputs.nixpkgs-darwin-unstable;
          };
        };
        plumbus = lib.mkDarwin {
          configPath = ./nix/hosts/plumbus/configuration.nix;
          nix-darwin = inputs.nix-darwin;
          home-manager = inputs.home-manager-darwin-unstable;
          channels = {
            stable = inputs.nixpkgs-darwin-stable;
            unstable = inputs.nixpkgs-darwin-unstable;
          };
        };
      };

      # Off NixOS: `nix build ~/.dotfiles#kaizen`.
      packages = inputs.nixos-unstable.lib.genAttrs [ "x86_64-linux" "aarch64-linux" ] (system: {
        kaizen = inputs.nixos-unstable.legacyPackages.${system}.callPackage ./kaizen/nix/package.nix { };
      });

      formatter = {
        x86_64-linux = inputs.nixos-unstable.legacyPackages.x86_64-linux.nixfmt-tree;
        aarch64-linux = inputs.nixos-unstable.legacyPackages.aarch64-linux.nixfmt-tree;
        aarch64-darwin = inputs.nixpkgs-darwin-unstable.legacyPackages.aarch64-darwin.nixfmt-tree;
      };

      devShells = import ./nix/devshells.nix { inherit inputs; };
    };
}
