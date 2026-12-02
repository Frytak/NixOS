{ config, lib, pkgs, ... }:

let
    moduleConfig = config.modules.system.databases;
    workstation = config.my.profiles.workstation;
in

{
    options.modules.system.databases = {
        postgresql.enable = lib.mkEnableOption "PostgreSQL" // { default = workstation; };
        mysql.enable = lib.mkEnableOption "MariaDB (MySQL-compatible)" // { default = workstation; };
    };

    config = lib.mkMerge [
        (lib.mkIf moduleConfig.postgresql.enable {
            services.postgresql.enable = true;
        })

        (lib.mkIf moduleConfig.mysql.enable {
            services.mysql = {
                enable = true;
                package = pkgs.mariadb;
            };
        })
    ];
}
