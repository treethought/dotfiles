# Shared configuration. Platform-specific modules are selected by flake target.
#   packages.nix  - everything installed (CLI tools, languages, fonts)
#   zsh.nix       - shell behaviour
#   fedora.nix / darwin.nix - per-OS bits, desktop.nix - needs a display
{ ... }:
{
  imports = [
    ./packages.nix
    ./zsh.nix
  ];

  # The Rex key bindings are linked by install.sh, with the rest of the config
  # files, so editing them needs no switch. Only nix/headless.nix enables
  # programs.rex and the server; every target gets the same init.lua.
  home.username = "treethought";
  home.stateVersion = "25.05"; # set once, don't bump later

  # This is what puts the home-manager command in ~/.nix-profile on a
  # standalone install. After a switch the package set is the only entry in the
  # profile, because the switch replaces it wholesale, so the command has to
  # come from home.packages rather than from a separate profile entry. The
  # first switch does not need it on PATH: bin/bootstrap-nix.sh runs the command
  # from the flake input instead of installing it.
  programs.home-manager.enable = true;

  # Environment for the whole login session (not just zsh)
  home.sessionVariables = {
    EDITOR = "nvim";
    DOTFILES = "$HOME/dotfiles";
    # bluesky-social Go modules are private. This keeps `go install` off the
    # public checksum database and proxy, which do not have them; authentication
    # comes from the gh credential helper in git/gitconfig. Go derives
    # GONOPROXY and GONOSUMDB from this, so one variable covers all three.
    GOPRIVATE = "github.com/bluesky-social/*";
  };

  home.sessionPath = [
    "$HOME/.local/bin"
    "$HOME/go/bin"
    "/home/linuxbrew/.linuxbrew/bin"
    "/home/linuxbrew/.linuxbrew/sbin"
  ];

  fonts.fontconfig.enable = true;

}
