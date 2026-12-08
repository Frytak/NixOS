{ config, lib, ... }:

let
  moduleConfig = config.modules.system.sound;
in

{
  options.modules.system.sound = {
    enable = lib.mkEnableOption "Default sound" // {
      default = config.my.profiles.desktop;
    };
  };

  config = lib.mkIf moduleConfig.enable {
    security.rtkit.enable = true;
    services.pipewire = {
      enable = true;
      alsa.enable = true;
      alsa.support32Bit = true;
      pulse.enable = true;
    };

    # JACK clients run through `pw-jack <app>`, which points them at
    # PipeWire's JACK library for that process only; the global
    # `services.pipewire.jack` integration does this for every process via
    # LD_LIBRARY_PATH.
    environment.systemPackages = [ config.services.pipewire.package.jack ];
  };
}
