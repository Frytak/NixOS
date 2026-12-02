{ config, lib, ... }:

let
    moduleConfig = config.modules.system.docker;
in

{
    options.modules.system.docker = {
        enable = lib.mkEnableOption "Docker" // { default = config.my.profiles.workstation; };
    };

    config = lib.mkIf moduleConfig.enable {
        virtualisation.docker.enable = true;
    };
}
