# Everything here is imported on every host.
#
#  - Core modules (boot loader, nix, locales, users, ssh, tailscale, sops, ...)
#    are always active and have no `enable` option.
#  - Optional modules have an `enable` option whose default comes from a
#    profile in ./profiles.nix, so hosts mostly just pick profiles.
#  - Hardware-specific modules (graphics) are enabled explicitly by the host.
{ pkgs, ... }:

{
    imports = [
        ./profiles.nix

        # Core
        ./avahi.nix
        ./boot_loader.nix
        ./home_manager.nix
        ./locales.nix
        ./network_manager.nix
        ./nix_settings.nix
        ./nixos_manager.nix
        ./ntfy.nix
        ./openssh.nix
        ./sops.nix
        ./tailscale.nix
        ./users.nix

        # Profile-driven
        ./bluetooth.nix
        ./databases.nix
        ./desktop.nix
        ./docker.nix
        ./documentation.nix
        ./fonts.nix
        ./gaming.nix
        ./hyprland.nix
        ./laptop.nix
        ./ollama.nix
        ./printers.nix
        ./sound.nix

        # Hardware
        ./graphics.nix
    ];

    # Remove unecessary preinstalled packages.
    environment.defaultPackages = [ ];
    services.xserver.desktopManager.xterm.enable = false;

    environment.systemPackages = with pkgs; [
        vim
        neovim
        git
    ];

    programs.nh = {
        enable = true;
        clean.enable = true;
        clean.extraArgs = "--keep-since 4d --keep 15 --no-gcroots";
        flake = "/etc/nixos";
    };
}
