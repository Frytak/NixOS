# Heavy software, only on hosts with the `workstation` profile.
{ lib, pkgs, osConfig, ... }:

lib.mkIf osConfig.my.profiles.workstation {
    home.packages = with pkgs; [
        blender
        davinci-resolve
        figma-linux
        inkscape
        android-studio
        zulu25 # Java 25
        unstable.lmstudio
        #unstable.osu-lazer
    ];
}
