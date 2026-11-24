{ config, lib, ... }:

let
    moduleConfig = config.modules.system.tailscale;
in

{
    options.modules.system.tailscale = {
        enable = lib.mkEnableOption "Tailscale VPN";
    };

    config = lib.mkIf moduleConfig.enable {
        services.tailscale = {
            enable = true;
            openFirewall = true;
        };

        networking.firewall.trustedInterfaces = [ "tailscale0" ];
    };
}
