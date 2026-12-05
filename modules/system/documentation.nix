{ config, lib, pkgs, ... }:

let
    moduleConfig = config.modules.system.documentation;
in

{
    options.modules.system.documentation = {
        enable = lib.mkEnableOption "developer man pages (syscalls, libc, POSIX)" // { default = config.my.profiles.desktop; };
    };

    config = lib.mkIf moduleConfig.enable {
        documentation = {
            enable = true;
            man.enable = true;
            # Installs the `devman` outputs of system packages (e.g. section 3 pages shipped by libraries).
            dev.enable = true;
            # Builds the whatis database so `man -k` / `apropos` work; adds some time to each rebuild.
            man.generateCaches = true;
        };

        environment.systemPackages = with pkgs; [
            man-pages        # Linux syscalls and glibc (sections 2, 3, 4, 5, 7).
            man-pages-posix  # POSIX specifications (sections 0p, 1p, 3p).
        ];
    };
}
