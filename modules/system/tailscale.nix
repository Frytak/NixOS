{ config, lib, ... }:

{
    config = {
        services.tailscale = {
            enable = true;
            openFirewall = true;
            extraSetFlags = [ "--ssh" ];
        };

        networking.firewall.trustedInterfaces = [ "tailscale0" ];
    };
}
