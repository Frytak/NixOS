# Only on hosts with the `gaming` profile.
{ lib, pkgs, osConfig, ... }:

lib.mkIf osConfig.my.profiles.gaming {
    modules.home.games = {
        enable = true;
        steam.enable = true;
    };

    home.packages = with pkgs; [
        (prismlauncher.override {
            additionalLibs = [ libxkbcommon libdecor ];
        })
        mgba
        everest-mons
    ];
}
