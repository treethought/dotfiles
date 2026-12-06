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

  # The key bindings are wanted on every target, but they must not pull the Rex
  # client in: only nix/headless.nix enables programs.rex and the server. So the
  # file is linked directly rather than through programs.rex.config, which lives
  # in a module imported by the devbox target alone. On a target without Rex
  # installed this file is inert until Rex.app reads it.
  xdg.configFile."rex/init.lua".source = ../rex/init.lua;

  home.username = "treethought";
  home.stateVersion = "25.05"; # set once, don't bump later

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
