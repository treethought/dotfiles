# Launchable applications, as opposed to the command-line tools in
# packages.nix. These need a display but not a particular desktop, so both the
# Fedora desktop targets and the Mac import this while the headless guest does
# not. Anything Wayland- or niri-specific belongs in desktop.nix instead.
#
# Packages from other flakes (colibri) arrive as pkgs attributes via
# nix/inputs.nix, so they are named here the same as a nixpkgs package.
{ pkgs, ... }:
{
  home.packages = with pkgs; [
    colibri # AT Protocol social client; upstream builds it for Linux and macOS
  ];
}
