# Flakes that provide PACKAGES, exposed as pkgs attributes so a module names
# them like any nixpkgs package: (with pkgs; [ colibri ]).
#
# Adding one is two lines, and only the first is unavoidable:
#   1. an input in flake.nix (the flake schema requires it), and
#   2. its name in pkgFlakes below.
#
# Then name pkgs.<name> in packages.nix or apps.nix. Targets never change.
#
# The whole inputs set is passed in rather than each flake individually, so this
# file stays a list of names instead of growing an argument per package.
#
# If the upstream flake publishes a Home Manager module instead of a package, it
# belongs in modules.nix, not here.
{ inputs }:
final: prev:
let
  # Flakes whose packages.<system>.default is what to install.
  pkgFlakes = [
    "colibri" # AT Protocol social client
  ];

  system = prev.stdenv.hostPlatform.system;
in
prev.lib.listToAttrs (map (name: {
    inherit name;
    value = inputs.${name}.packages.${system}.default;
  })
  pkgFlakes)
