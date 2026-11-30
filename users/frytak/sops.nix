{ config, lib, ... }:

let
    # Set to true after creating and `git add`-ing secrets/secrets.yaml.
    enableSecrets = true;
in

lib.mkIf enableSecrets {
    sops = {
        age.keyFile = "${config.xdg.configHome}/sops/age/keys.txt";
        defaultSopsFile = ../../secrets/secrets.yaml;

        secrets = {
            "bbm/ip" = { };
            "bbm/mac" = { };
            "bbm/port" = { };

            "ssh/id_ed25519_github" = {
                path = "${config.home.homeDirectory}/.ssh/id_ed25519_github";
                mode = "0600";
            };
            "ssh/id_ed25519_BBM" = {
                path = "${config.home.homeDirectory}/.ssh/id_ed25519_BBM";
                mode = "0600";
            };
        };

        templates."bbm-wol.env" = {
            path = "${config.xdg.configHome}/sops-nix/bbm-wol.env";
            mode = "0600";
            content = ''
                BBM_IP=${config.sops.placeholder."bbm/ip"}
                BBM_MAC=${config.sops.placeholder."bbm/mac"}
                BBM_PORT=${config.sops.placeholder."bbm/port"}
            '';
        };
    };
}
