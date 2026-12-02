# Small desktop bits that do not deserve their own module. The bigger desktop
# pieces (hyprland, sound, bluetooth, printers, fonts) are separate modules
# whose `enable` defaults to `my.profiles.desktop`.
{ config, lib, ... }:

{
    config = lib.mkIf config.my.profiles.desktop {
        services.gnome.gnome-keyring.enable = true;
        security.pam.services.login.enableGnomeKeyring = true;

        services.input-remapper.enable = true;
    };
}
