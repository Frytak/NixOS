# The single place where users are declared, both as system accounts and as
# home-manager configurations. Host-specific home-manager settings for the
# graphical user live in hosts/<host>/home.nix and are added by the host.
{ pkgs, ... }:

{
  users.users.frytak = {
    isNormalUser = true;
    shell = pkgs.bashInteractive;
    extraGroups = [
      "nixos_manager"
      "wheel"
      "networkmanager"
      "docker"
      "jackaudio"
      "scanner"
      "lp"
      "adbusers"
      "audio"
      "video"
      "uinput"
    ];
  };

  home-manager.users = {
    root.imports = [ ../../users/root ];
    frytak.imports = [ ../../users/frytak ];
  };
}
