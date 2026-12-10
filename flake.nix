{
  description = "NixOS and home-manager configuration for Frytak's machines (BBM, Pavilion).";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";
    nixpkgs-unstable.url = "github:NixOS/nixpkgs/nixos-unstable";
    flake-parts.url = "github:hercules-ci/flake-parts";

    treefmt-nix = {
      url = "github:numtide/treefmt-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    pre-commit-hooks = {
      url = "github:cachix/pre-commit-hooks.nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    home-manager = {
      url = "github:nix-community/home-manager/release-26.11";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    firefox-addons = {
      url = "gitlab:rycee/nur-expressions?dir=pkgs/firefox-addons";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nixvim = {
      url = "github:nix-community/nixvim/nixos-26.11";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Follows nixpkgs, home-manager and nixvim so Neovim is built from the
    # same release as the system; its home module builds with the system's
    # `pkgs`, so `nixpkgs.config` here applies to it.
    frytak-nixvim = {
      url = "github:Frytak/NixvimConfig";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.home-manager.follows = "home-manager";
      inputs.nixvim.follows = "nixvim";
    };

    vicinae-extensions = {
      url = "github:vicinaehq/extensions";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    noctalia = {
      url = "github:noctalia-dev/noctalia";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    helium = {
      url = "github:schembriaiden/helium-browser-nix-flake";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    inputs@{
      self,
      nixpkgs,
      flake-parts,
      home-manager,
      ...
    }:
    let
      hosts = [
        "BBM"
        "Pavilion"
      ];

      overlays = [
        (import ./overlays { inherit inputs; })
        inputs.helium.overlays.default
      ];

      # A host is just a directory under ./hosts. What it runs is decided by
      # the `my.profiles.*` it turns on (see modules/system/profiles.nix).
      mkHost =
        hostName:
        nixpkgs.lib.nixosSystem {
          modules = [
            ./modules/system
            ./hosts/${hostName}
            home-manager.nixosModules.home-manager
            inputs.sops-nix.nixosModules.sops
            {
              networking.hostName = hostName;
              nixpkgs.overlays = overlays;
            }
          ];
          specialArgs = { inherit self inputs; };
        };
    in
    flake-parts.lib.mkFlake { inherit inputs; } {
      # Every host is x86_64-linux, so the tooling outputs (formatter, checks,
      # dev shell) are only built for that system.
      systems = [ "x86_64-linux" ];

      imports = [
        inputs.treefmt-nix.flakeModule
        inputs.pre-commit-hooks.flakeModule
      ];

      flake.nixosConfigurations = nixpkgs.lib.genAttrs hosts mkHost;

      perSystem =
        { config, pkgs, ... }:
        let
          # Evaluates every host and check of the exact commit being pushed
          # without building anything, so a push stays quick and never builds
          # another host's closure. Checking the commit rather than the working
          # tree means uncommitted or unstaged files cannot make a broken commit
          # pass. pre-commit exports the pushed commit as PRE_COMMIT_TO_REF.
          checkPushedRev = pkgs.writeShellApplication {
            name = "check-pushed-rev";
            runtimeInputs = [ pkgs.git ];
            text = ''
              rev="''${PRE_COMMIT_TO_REF:-$(git rev-parse HEAD)}"
              root="$(git rev-parse --show-toplevel)"
              echo "Evaluating every host and check for $rev ..."
              nix flake check --no-build "git+file://$root?rev=$rev"
            '';
          };

          # nixfmt replaces each file with a new one and then restores its
          # owner, which fails for users who can write to /etc/nixos only
          # through the nixos_manager group (files there are owned by root,
          # see modules/system/nixos_manager.nix). Writing the result back into
          # the existing file keeps its owner, group and ACLs.
          nixfmtInPlace = pkgs.writeShellApplication {
            name = "nixfmt";
            runtimeInputs = [
              pkgs.nixfmt
              pkgs.coreutils
            ];
            text = ''
              flags=()
              files=()
              for arg in "$@"; do
                case "$arg" in
                  -*) flags+=("$arg") ;;
                  *) files+=("$arg") ;;
                esac
              done

              tmp="$(mktemp)"
              trap 'rm -f "$tmp"' EXIT
              for file in "''${files[@]}"; do
                nixfmt "''${flags[@]}" - < "$file" > "$tmp"
                cmp -s "$tmp" "$file" || cat "$tmp" > "$file"
              done
            '';
          };
        in
        {
          # Building each host's system closure is what proves the
          # configuration works, so every host is a check.
          checks = nixpkgs.lib.genAttrs hosts (
            host: self.nixosConfigurations.${host}.config.system.build.toplevel
          );

          devShells.default = pkgs.mkShell {
            name = "nixos-config";
            packages = [ config.treefmt.build.wrapper ] ++ config.pre-commit.settings.enabledPackages;
            shellHook = config.pre-commit.installationScript;
          };

          # Provides `nix fmt` and `checks.treefmt`.
          treefmt = {
            programs.nixfmt = {
              enable = true;
              package = nixfmtInPlace;
            };
            programs.deadnix.enable = true;
            programs.statix.enable = true;
          };

          # Installed into .git/hooks by `nix develop` (or direnv); also runs
          # as `checks.pre-commit`.
          pre-commit.settings.hooks = {
            treefmt.enable = true;
            convco.enable = true;

            eval-hosts = {
              enable = true;
              name = "nix flake check --no-build (evaluates every host)";
              entry = nixpkgs.lib.getExe checkPushedRev;
              stages = [ "pre-push" ];
              pass_filenames = false;
              always_run = true;
            };
          };
        };
    };
}
