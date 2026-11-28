{ pkgs, ... }:

let
    USER = "root";
    HOME = "/" + USER;
in

{
    home = {
        stateVersion = "25.05";
        username = USER;
        homeDirectory = HOME;
    };

    programs.bash.enable = true;

    home.packages = with pkgs; [
        rsync
    ];

    modules.home = {
        frytak-nixvim.enable = true;
        git.enable = true;
        hyfetch.enable = true;
    };
}
