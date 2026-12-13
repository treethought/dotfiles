# Machine module for the Framework Desktop, imported only by the target that runs
# on it. What is specific here is the Strix Halo APU: the iGPU has no memory of
# its own, so how large a model can run is a question of how much system RAM the
# driver is willing to hand it, not of a separate VRAM budget. docs/hardware.md
# has the measurements, and the kernel cmdline knobs that change them.
{ config, ... }:
{
  # Ollama runs as a user service, not from the vendor installer: that script
  # installs a root systemd service and a self-updating binary in /usr/local, and
  # neither is something Home Manager can roll back.
  #
  # The ROCm build is in the binary cache, and its AMDGPU_TARGETS list includes
  # this APU (gfx1151), so nothing compiles locally. If a later ROCm drops that
  # target, `acceleration = "vulkan"` is the fallback; if the runtime ever
  # misdetects the device, set HSA_OVERRIDE_GFX_VERSION=11.5.1 here.
  services.ollama = {
    enable = true;
    acceleration = "rocm";
    host = "127.0.0.1";
    port = 11434;

    environmentVariables = {
      # Weights stay in the home directory for now. Move this to a subvolume
      # outside home the day `snapper list-configs` stops being empty, for the
      # same reason /nix has its own: a snapshot should not carry tens of
      # gigabytes of model files.
      OLLAMA_MODELS = "${config.home.homeDirectory}/.ollama/models";

      # One resident model. The default can hold several for concurrent requests,
      # and on a machine whose GPU budget is system RAM that trades away the
      # memory a desktop app wants for a second model nobody asked for.
      OLLAMA_MAX_LOADED_MODELS = "1";
    };
  };
}
