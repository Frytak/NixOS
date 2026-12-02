{ config, lib, pkgs, ... }:

{
    config = {
        networking.networkmanager.enable = true;
        networking.firewall = {
            enable = true;
            checkReversePath = "loose";
        };
    };
}
