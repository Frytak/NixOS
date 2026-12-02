{ config, lib, ... }:

let
    moduleConfig = config.modules.system.gaming;
in

{
    options.modules.system.gaming = {
        enable = lib.mkEnableOption "Steam" // { default = config.my.profiles.gaming; };
    };

    config = lib.mkIf moduleConfig.enable {
        programs.steam = {
            enable = true;
            gamescopeSession.enable = true;
            protontricks.enable = true;
            remotePlay.openFirewall = true;
            dedicatedServer.openFirewall = true;
            localNetworkGameTransfers.openFirewall = true;
        };
    };
}
