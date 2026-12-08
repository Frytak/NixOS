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

      # Fine-grained GitHub token with no permissions; it only raises the API
      # rate limit Nix hits when fetching `github:` flake inputs.
      "github/nix-token" = { };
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

    templates."nix-access-tokens.conf" = {
      mode = "0400";
      content = ''
        access-tokens = github.com=${config.sops.placeholder."github/nix-token"}
      '';
    };
  };

  # Anonymous GitHub API access is limited to 60 requests/hour per IP, which a
  # single `nix flake update` can exhaust on a shared address. `!include`
  # skips a missing file, so Nix still works before sops has rendered it.
  nix.extraOptions = ''
    !include ${config.sops.templates."nix-access-tokens.conf".path}
  '';
}
