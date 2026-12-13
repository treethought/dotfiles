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
    # Colibri desktop app (Framework and Mac only).
    #
    # Pinned to a revision, not to the branch. Earlier pinning to `main` let
    # `nix flake update` move it to a commit whose pnpm dependency hash is stale,
    # and the workstation switch then failed with a fixed-output hash mismatch on
    # colibri-social-pnpm-deps. Pinning the revision means an update cannot move
    # it, so this stays reproducible until someone deliberately changes it.
    #
    # TO UPDATE: check whether upstream fixed the hash, then replace the revision
    # below with the new one and run `nix flake update`. Verify with:
    #   nix build --impure --no-link --expr \
    #     'let f = builtins.getFlake "/path/to/dotfiles"; in
    #      (f.inputs.nixpkgs.legacyPackages.x86_64-linux.extend
    #        (import ./nix/inputs.nix { inputs = f.inputs; })).colibri'
    # The last known-good build is 0.8.0 at 7321d8ae; the revision that fails is
    # 54f5da61 (colibri-social 0.8.3, stale pnpm-deps hash).
    colibri.url = "github:colibri-social/colibri.social/7321d8ae28169909b7905f913094671b5d7b2cb1";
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
      # variation is a module a machine adds, which is why this is one
      # definition with arguments rather than two targets that happen to list
      # the same modules. `hardwareModules` are chassis workarounds, and
      # `extraModules` are host roles: the workstation hosts a Rex server that
      # the Mac and the laptop reach over the tailnet, and the Framework does
      # not, so only the workstation passes Rex's modules.
      mkFedoraDesktop = system: hardwareModules: extraModules:
        mkHome system ([
          moduleFlakes.flatpak
          ./nix/fedora.nix
          ./nix/apps.nix
          ./nix/desktop.nix
          ./nix/ops.nix
        ] ++ extraModules ++ hardwareModules);
    in {
      homeConfigurations = {
        # The Framework Desktop:  home-manager switch --flake ~/dotfiles#workstation
        # This is the machine that hosts the Rex server other machines reach, and
        # the only one with the memory to serve models locally, so it is the only
        # target that carries the desktop's hardware module.
        "workstation" = mkFedoraDesktop "x86_64-linux" [ ./nix/hardware/framework-desktop.nix ] [ moduleFlakes.rex ./nix/rex.nix ];

        # The Framework 13 laptop:  home-manager switch --flake ~/dotfiles#laptop
        # A workstation plus its chassis workarounds. Named for the form factor
        # rather than the brand, since only the hardware module is brand-specific.
        # No Rex yet: it would enroll a second tailnet node and take over ssh
        # configuration on a machine that does not need a server.
        "laptop" = mkFedoraDesktop "x86_64-linux" [ ./nix/hardware/framework13.nix ] [ ];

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
          ./nix/rex.nix
          ./nix/headless.nix
        ];
      };
    };
}
