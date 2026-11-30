{ config, inputs, pkgs, systemName, lib, ... }@args:

{
    imports = [
        ./hardware-configuration.nix
        ../../modules/system
    ];

    system.stateVersion = "26.05";

    programs.steam = {
        enable = true;
        gamescopeSession.enable = true;
        protontricks.enable = true;
        remotePlay.openFirewall = true;
        dedicatedServer.openFirewall = true;
    };

    # Enable default system configuration
    modules.system = {
        boot_loader.enable = true;
        home-manager.enable = true;
        nix_settings.enable = true;
        users.enable = true;
        locales.enable = true;
        fonts.enable = true;
        sound.enable = true;
        network-manager.enable = true;
        bluetooth.enable = true;
        printers.enable = true;
        hyprland.enable = true;

        graphics = {
            enable = true;
            amdgpuBusId = "PCI:5:0:0";
        };
        openssh = {
            enable = true;
            permitTunnel = true;
        };
        sops.enable = true;
        tailscale.enable = true;
        ntfy.enable = true;
        avahi.enable = true;
        databases = {
            enable = true;
            mysql.enable = true;
        };
    };

    # Patch i2c_hid / i2c_hid_acpi out-of-tree so the ELAN0718 touchpad
    # retries transient EREMOTEIO (-121) errors during probe/xfer/input and
    # recovers cleanly from missed/malformed events or unexpected resets.
    boot.extraModulePackages = [
        (pkgs.callPackage ./i2c-hid-patched.nix {
            kernel = config.boot.kernelPackages.kernel;
        })
    ];

    # Ensure psmouse does not stay bound to the PS/2 side of the same physical
    # ELAN0718 touchpad controller while i2c_hid_acpi drives it over I2C-HID
    # (serio0 keyboard uses atkbd, not psmouse).
    boot.blacklistedKernelModules = [ "psmouse" ];

    # Prevent AMD DesignWare I2C (AMDI0010:01) and ELAN0718 from aggressively
    # runtime-suspending and dropping I2C transactions with EREMOTEIO (-121).
    services.udev.extraRules = ''
        ACTION=="add|change", SUBSYSTEM=="platform", KERNEL=="AMDI0010:01", ATTR{power/control}="on"
        ACTION=="add|change", SUBSYSTEM=="i2c", KERNEL=="i2c-ELAN0718:*", ATTR{power/control}="on"
    '';

    # TODO: Tablet drivers
    hardware.opentabletdriver.enable = true;

    boot.tmp.cleanOnBoot = true;

    services.flatpak.enable = true;

    virtualisation.docker.enable = true;

    services = {
        input-remapper.enable = true;
        logmein-hamachi.enable = true;
        upower.enable = true;
        power-profiles-daemon.enable = true;
    };
}
