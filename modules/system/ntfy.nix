{ config, lib, ... }:

let
    moduleConfig = config.modules.system.ntfy;
in

{
    options.modules.system.ntfy = {
        enable = lib.mkEnableOption "Local ntfy-sh notification server";

        port = lib.mkOption {
            type = lib.types.port;
            default = 2586;
            description = "HTTP port for ntfy-sh (reachable on localhost and trusted interfaces like tailscale0).";
        };
    };

    config = lib.mkIf moduleConfig.enable {
        services.ntfy-sh = {
            enable = true;
            settings = {
                base-url = "http://${lib.toLower config.networking.hostName}:${toString moduleConfig.port}";
                listen-http = ":${toString moduleConfig.port}";
                cache-duration = "24h";
                keepalive-interval = "45s";
            };
        };
    };
}
