# Flakes that provide HOME MANAGER MODULES. They are not packages, so they
# cannot be an overlay: a module declares options (programs.*, services.*) and
# the targets import it to make those options exist.
#
# Add one here only when the upstream flake publishes a Home Manager module. If
# it publishes a plain package, it belongs in inputs.nix instead.
#
# The cost of a module flake, in four places:
#   1. an input in flake.nix,
#   2. its name in the `outputs` argument list,
#   3. a line here,
#   4. that attribute in the `modules` list of each target that needs it.
#
# Unlike a package, a module has to be listed per target, because it only takes
# effect in the configurations that import it.
{ rex, nix-flatpak, ... }: {
  # programs.rex, services.rex, services.rex.tailscale. Used by the devbox.
  rex = rex.homeManagerModules.default;

  # The declarative Flatpak module. Used by the Fedora desktop targets, whose
  # nix/flatpak.nix then sets flatpak.* options.
  flatpak = nix-flatpak.homeManagerModules.nix-flatpak;
}
