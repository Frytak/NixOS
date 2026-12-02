{ config, pkgs, ... }:

{
    imports = [
        ./hardware-configuration.nix
    ];

    system.stateVersion = "26.05";

    # No `workstation`: heavy software stays on BBM.
    my.profiles = {
        desktop = true;
        laptop = true;
        gaming = true;
    };

    home-manager.users.frytak.imports = [ ./home.nix ];

    modules.system = {
        graphics = {
            enable = true;
            amdgpuBusId = "PCI:5:0:0";
        };
        openssh.permitTunnel = true;

        # Needed for studies, without pulling in the whole workstation profile.
        docker.enable = true;
        databases.mysql.enable = true;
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

    # Drawing tablet
    hardware.opentabletdriver.enable = true;

    boot.tmp.cleanOnBoot = true;
}
