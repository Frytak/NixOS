{ config, lib, pkgs, ... }:

let
    moduleConfig = config.modules.system.sops;
in

{
    options.modules.system.sops = {
        enable = lib.mkEnableOption "sops-nix secrets management";
    };

    config = lib.mkIf moduleConfig.enable {
        environment.systemPackages = with pkgs; [
            sops
            age
            ssh-to-age
        ];

        # Decrypt system-level secrets using each host's OpenSSH Ed25519 host key.
        sops.age.sshKeyPaths = [ "/etc/ssh/ssh_host_ed25519_key" ];
    };
}
