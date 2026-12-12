# Rex, the terminal multiplexer: the CLI everywhere it runs, and a personal
# server where one should be reachable from other machines. Imported by the
# devbox and by the workstation, which are the two targets that host a server.
#
# Everything here is Rex's own recommended setup. `services.rex.enable` implies
# `programs.rex.enable`, and both `terminfo` and `sshGuard` default to true while
# a package is installed, so neither is set here. Turning one off is what breaks
# things: the terminfo entry without the guard makes a pane claim `xterm-rex`
# while ssh forwards it to hosts that cannot resolve the name.
{ ... }:
{
  # The guard works through `programs.ssh`, which is the one thing this module
  # has to state: home-manager only writes ~/.ssh/config when that module is on,
  # and without it the guard cannot be included and Rex warns. Home Manager then
  # owns the file, so a hand-written ~/.ssh/config has to be moved into
  # `programs.ssh` settings or kept in an ignored private file.
  programs.ssh = {
    enable = true;
    enableDefaultConfig = false;
  };

  services.rex.enable = true;

  # The server runs its own Tailscale node, separate from this host's tailscaled
  # and from the one Rex.app runs on the Mac. Reaching the server therefore does
  # not depend on which Tailscale account this host or the Mac is signed in to,
  # and each node keeps its own saved login. That also keeps the address stable
  # on a host whose tailscaled switches accounts, because the node never moves.
  # Enroll once by following the sign-in link in `rex server status` or the
  # service log; only the account that enrolled the node may connect.
  #
  # The node is named <host>-rex, the same way Rex.app names its own node, so
  # several hosts each get a distinct tailnet name instead of colliding on the
  # default of "rex". systemd expands %H to the short hostname in ExecStart, so
  # the name follows the machine with no --impure and no per-host flake edit.
  # The address is https://<host>-rex.<tailnet>.ts.net.
  #
  # This belongs here rather than in `rex server tailscale on`, which lasts
  # only until the server stops and is lost on the next restart. Renaming the
  # node enrolls a new one, because each name has its own saved identity.
  services.rex.tailscale = {
    enable = true;
    hostname = "%H-rex";
  };
}
