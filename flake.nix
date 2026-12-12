{
  description = "treethought dotfiles: shared and platform-specific Home Manager configurations";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # NUR: community package repos (e.g. Charm's, for crush)
    nur = {
      url = "github:nix-community/NUR";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # Declarative Flatpak apps (Linux only), see nix/flatpak.nix
    nix-flatpak.url = "github:gmodena/nix-flatpak/?ref=latest";
    # Rex terminal multiplexer and Home Manager server module (devbox only)
    rex.url = "https://pkgs.superlogical.com/rex/nix/stable.tar.gz";
    # Colibri desktop app (Framework and Mac only)
    colibri.url = "github:colibri-social/colibri.social";
  };

  outputs = inputs@{ nixpkgs, home-manager, nur, nix-flatpak, rex, ... }:
    let
      # Every input that is not nixpkgs, home-manager, or nur is grouped by what
      # it provides. nix/inputs.nix takes the whole inputs set (packages become
      # pkgs attributes); nix/modules.nix re-exports the Home Manager modules.
      # Neither needs editing here when a package is added.
      moduleFlakes = import ./nix/modules.nix { inherit rex nix-flatpak; };

      mkHome = system: modules:
        home-manager.lib.homeManagerConfiguration {
          pkgs = import nixpkgs {
            inherit system;
            config.allowUnfree = true;
            overlays = [
              nur.overlays.default # adds pkgs.nur.repos.*
              (import ./nix/inputs.nix { inherit inputs; }) # adds pkgs.colibri
            ];
          };
          modules = [ ./nix/common.nix ] ++ modules;
        };

      # Every Fedora desktop machine is the same set of capabilities. The only
      # variation is a chassis workaround module, if the machine has one, which
      # is why this is one definition with an argument rather than two targets
      # that happen to list the same five modules.
      mkFedoraDesktop = system: hardwareModules:
        mkHome system ([
          moduleFlakes.flatpak
          ./nix/fedora.nix
          ./nix/apps.nix
          ./nix/desktop.nix
          ./nix/ops.nix
        ] ++ hardwareModules);
    in {
      homeConfigurations = {
        # Fedora desktop, generic:  home-manager switch --flake ~/dotfiles#workstation
        "workstation" = mkFedoraDesktop "x86_64-linux" [ ];

        # The Framework 13 laptop:  home-manager switch --flake ~/dotfiles#laptop
        # A workstation plus its chassis workarounds. Named for the form factor
        # rather than the brand, since only the hardware module is brand-specific.
        "laptop" = mkFedoraDesktop "x86_64-linux" [ ./nix/hardware/framework13.nix ];

        # Work Mac:                 home-manager switch --flake ~/dotfiles#mac
        # No desktop module yet: it is Wayland-fedora specific today.
        "mac" = mkHome "aarch64-darwin" [
          ./nix/darwin.nix
          ./nix/apps.nix
        ];
        # Headless Fedora dev VM on the Proxmox host:
        #                           home-manager switch --flake ~/dotfiles#devbox
        "devbox" = mkHome "x86_64-linux" [
          ./nix/fedora.nix
          moduleFlakes.rex
          ./nix/headless.nix
        ];
      };
    };
}
