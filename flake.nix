{
    description = "Configuration of Frytak's NixOS.";
    
    inputs = {
        nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.05";
        nixpkgs-unstable.url = "github:NixOS/nixpkgs/nixos-unstable";
        
        home-manager = {
            url = "github:nix-community/home-manager/release-26.05";
            inputs.nixpkgs.follows = "nixpkgs";
        };

        firefox-addons = {
            url = "gitlab:rycee/nur-expressions?dir=pkgs/firefox-addons";
            inputs.nixpkgs.follows = "nixpkgs";
        };

        frytak-nixvim = {
            url = "github:Frytak/NixvimConfig";
            inputs.nixpkgs.follows = "nixpkgs";
            inputs.home-manager.follows = "home-manager";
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
    
    outputs = { self, nixpkgs, home-manager, ... }@inputs:
    let
        overlays = [
            (import ./overlays { inherit inputs; })
            inputs.helium.overlays.default
        ];

        # A host is just a directory under ./hosts. What it runs is decided by
        # the `my.profiles.*` it turns on (see modules/system/profiles.nix).
        mkHost = hostName: nixpkgs.lib.nixosSystem {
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
    {
        nixosConfigurations = nixpkgs.lib.genAttrs [ "BBM" "Pavilion" ] mkHost;
    };
}
