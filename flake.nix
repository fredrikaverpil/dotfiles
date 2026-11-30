{
  description = "Fredrik's unified Nix configurations";

  # NOTE: The extra caches below are only honored for users in `trusted-users`,
  # which is set in the system config (Darwin: nix.settings.trusted-users in
  # nix/shared/system/darwin.nix; Pi: see nix/hosts/rpi5-homelab/README.md).
  # Do NOT hand-edit /etc/nix/nix.conf — nix-darwin regenerates it on rebuild.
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
    # Mixed stability approach:
    # - NixOS desktops/laptops: nixos-unstable + home-manager-unstable,
    #   except wily: nixos-stable + home-manager-stable
    # - Darwin/macOS: nixpkgs-unstable + nix-darwin + home-manager-unstable
    # - Raspberry Pi: Anchored to nixos-raspberrypi's pinned nixpkgs
    #   (home-manager-rpi + disko follow that pin so kernel builds hit
    #   nixos-raspberrypi.cachix.org and unstable updates cannot break the Pi)
    #
    # Each platform uses its own nixpkgs branches (nixos-stable/nixos-unstable
    # on NixOS, nixpkgs-stable/nixpkgs-unstable on Darwin) for both the OS and
    # home-manager/devshells, so hosts get platform-tested binary cache hits and
    # do not pull duplicate nixpkgs closures.
    #
    # Version alignment references:
    # - home-manager releases (release-* branches): https://github.com/nix-community/home-manager/branches/all?query=release-
    # - Darwin state versions: https://github.com/LnL7/nix-darwin/blob/master/modules/system/default.nix

    # Nixpkgs channels
    nixos-stable.url = "github:NixOS/nixpkgs/nixos-26.11";
    nixos-unstable.url = "github:NixOS/nixpkgs/nixos-unstable";
    nixpkgs-stable.url = "github:NixOS/nixpkgs/nixpkgs-26.05-darwin";
    nixpkgs-unstable.url = "github:NixOS/nixpkgs/nixpkgs-unstable";

    # System frameworks
    nix-darwin = {
      url = "github:LnL7/nix-darwin";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
    };
    # NOTE: Do NOT make nixos-raspberrypi follow another nixpkgs: the Pi
    # system is instantiated from its pinned nixpkgs, and the upstream binary
    # cache only serves kernels built against that pin.
    nixos-raspberrypi.url = "github:nvmd/nixos-raspberrypi/main";
    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixos-raspberrypi/nixpkgs";
    };

    # Home Manager
    home-manager-unstable = {
      url = "github:nix-community/home-manager/master";
      inputs.nixpkgs.follows = "nixos-unstable";
    };
    home-manager-stable = {
      # NOTE: The branch must match the release of nixos-stable.
      url = "github:nix-community/home-manager/release-26.11";
      inputs.nixpkgs.follows = "nixos-stable";
    };
    home-manager-rpi = {
      # NOTE: The branch must match the release of nixos-raspberrypi's pinned
      # nixpkgs (check `nixpkgs.original.ref` under the nixos-raspberrypi node
      # in flake.lock). Bump this branch when updating nixos-raspberrypi.
      url = "github:nix-community/home-manager/release-26.05";
      inputs.nixpkgs.follows = "nixos-raspberrypi/nixpkgs";
    };

    # Extra package flakes
    # AI coding agent CLIs (codex, gemini-cli, pi, ...), updated daily upstream.
    # NOTE: Do NOT make this follow another nixpkgs: packages are built and
    # cached against its own pinned nixpkgs-unstable, and cache.numtide.com
    # only serves those builds.
    llm-agents.url = "github:numtide/llm-agents.nix";
    # Zen's normal upstream release channel is named Beta; Twilight is nightly.
    zen-browser = {
      url = "github:0xc000022070/zen-browser-flake/beta";
      inputs.nixpkgs.follows = "nixos-unstable";
      inputs.home-manager.follows = "home-manager-unstable";
    };
    dux-calendar = {
      url = "github:duxlabs-dev/dux-calendar";
      inputs.nixpkgs.follows = "nixos-unstable";
    };
  };

  outputs =
    { self, ... }@inputs:
    let
      lib = import ./nix/lib { inherit inputs; };
    in
    {
      overlays.default = import ./nix/shared/overlays;

      nixosConfigurations = {
        renoir = lib.mkNixos {
          configPath = ./nix/hosts/renoir/configuration.nix;
          nixpkgs = inputs.nixos-unstable;
          home-manager = inputs.home-manager-unstable;
        };
        wily = lib.mkNixos {
          configPath = ./nix/hosts/wily/configuration.nix;
          nixpkgs = inputs.nixos-stable;
          home-manager = inputs.home-manager-stable;
        };
        rpi5-homelab = lib.mkRpiNixos {
          configPath = ./nix/hosts/rpi5-homelab/configuration.nix;
          nixos-raspberrypi = inputs.nixos-raspberrypi;
          home-manager = inputs.home-manager-rpi;
        };
      };

      darwinConfigurations = {
        zap = lib.mkDarwin {
          configPath = ./nix/hosts/zap/configuration.nix;
          nix-darwin = inputs.nix-darwin;
          home-manager = inputs.home-manager-unstable;
        };
        plumbus = lib.mkDarwin {
          configPath = ./nix/hosts/plumbus/configuration.nix;
          nix-darwin = inputs.nix-darwin;
          home-manager = inputs.home-manager-unstable;
        };
      };

      # `kaizen` off NixOS: `nix build ~/.dotfiles#kaizen`.
      packages = inputs.nixos-unstable.lib.genAttrs [ "x86_64-linux" "aarch64-linux" ] (system: {
        kaizen = inputs.nixos-unstable.legacyPackages.${system}.callPackage ./kaizen/nix/package.nix { };
      });

      # Formatters for `nix fmt`: nixfmt over the tree, via treefmt.
      formatter = {
        x86_64-linux = inputs.nixos-unstable.legacyPackages.x86_64-linux.nixfmt-tree;
        aarch64-linux = inputs.nixos-unstable.legacyPackages.aarch64-linux.nixfmt-tree;
        aarch64-darwin = inputs.nixpkgs-unstable.legacyPackages.aarch64-darwin.nixfmt-tree;
      };

      # Dev shells (`dev` = shared Neovim toolchain; `default` = repo QML tooling).
      devShells = import ./nix/devshells.nix { inherit inputs; };
    };
}
