# Workarounds for a specific machine's hardware, imported by the target that
# runs on it. Kept apart from the capability modules so a desktop with the same
# operating system and desktop environment does not inherit quirks that only
# apply to one chassis.
{ pkgs, ... }:
{
  # The Framework 13's internal mic keeps +30 dB of preamp boost on top of a
  # maxed capture gain, which drives the ADC into a square wave, so the input
  # clips instead of tracking level. It is not part of WirePlumber's volume
  # model, so it never shows up in a mixer GUI and has to be reset by control.
  # Remove this unit if a future codec default is sane.
  systemd.user.services.internal-mic-boost = {
    Unit = {
      Description = "Zero the Framework internal mic preamp boost";
      After = [ "wireplumber.service" ];
      Wants = [ "wireplumber.service" ];
    };
    Service = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = "${pkgs.bash}/bin/bash -c 'for _ in {1..30}; do ${pkgs.alsa-utils}/bin/amixer -c PCH cget numid=9 >/dev/null 2>&1 && break; sleep 1; done; ${pkgs.alsa-utils}/bin/amixer -c PCH cset numid=9 0'";
    };
    Install.WantedBy = [ "default.target" ];
  };
}
