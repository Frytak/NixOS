{ inputs, self, ... }:

{
    home-manager = {
        useGlobalPkgs = true;
        useUserPackages = true;

        # Available to every user. Home modules are off until a user enables
        # them; host/profile facts are read through `osConfig`.
        sharedModules = [
            ../home
            inputs.frytak-nixvim.homeModules.default
            inputs.noctalia.homeModules.default
            inputs.sops-nix.homeManagerModules.sops
        ];

        extraSpecialArgs = {
            inherit self inputs;
        };
    };
}
