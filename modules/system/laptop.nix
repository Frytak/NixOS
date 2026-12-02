{ config, lib, ... }:

{
    config = lib.mkIf config.my.profiles.laptop {
        services = {
            upower.enable = true;
            power-profiles-daemon.enable = true;
        };
    };
}
