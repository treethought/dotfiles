# Tools that only make sense without a display, so guests get them and the laptop
# does not. Imported by the devbox target alone.
{ pkgs, ... }:
{
  # Rex.app on the Mac connects to this personal server over SSH. There is no
  # Linux Rex client yet, so the graphical Framework target does not install it.
  programs.ssh = {
    enable = true;
    enableDefaultConfig = false;
  };
  programs.rex.enable = true;
  services.rex.enable = true;

  # The server runs its own Tailscale node, separate from this host's tailscaled
  # and from the one Rex.app runs on the Mac. Reaching the server therefore
  # does not depend on which Tailscale account this host or the Mac is signed
  # in to, and each node keeps its own saved login. Enroll once by following
  # the sign-in link in `rex server status` or the service log; only the
  # account that enrolled the node may connect.
  #
  # The node is named <host>-rex, the same way Rex.app names its own node, so
  # several guests each get a distinct tailnet name instead of colliding on the
  # default of "rex". systemd expands %H to the short hostname in ExecStart, so
  # the name follows the guest that create-devbox.sh names, with no --impure
  # and no per-guest flake edit. The address is
  # https://<host>-rex.<tailnet>.ts.net.
  #
  # This belongs here rather than in `rex server tailscale on`, which lasts
  # only until the server stops and is lost on the next restart. Renaming the
  # node enrolls a new one, because each name has its own saved identity.
  services.rex.tailscale = {
    enable = true;
    hostname = "%H-rex";
  };

  home.packages = with pkgs; [
    # Headless Obsidian Sync client, so a guest can read the vault without a GUI.
    # It is a separate client to the Flatpak app on the laptop: authenticate it
    # once with `ob login`, and do not point two clients at one vault on one host.
    obsidian-headless
  ];

  # obsidian-sync runs inside the vault, so no path is passed on the command
  # line and `ob` keeps its own state under ~/.config. The condition keeps the
  # unit inactive until a vault exists, and the bootstrap only enables it after
  # setup succeeds.
  systemd.user.services.obsidian-sync = {
    Unit = {
      Description = "Obsidian Sync (headless)";
      After = [ "network-online.target" ];
      ConditionPathExists = "%h/robovault";
    };
    Service = {
      WorkingDirectory = "%h/robovault";
      ExecStart = "${pkgs.obsidian-headless}/bin/ob sync --continuous";
      Restart = "on-failure";
      RestartSec = 30;
    };
    Install.WantedBy = [ "default.target" ];
  };
}
