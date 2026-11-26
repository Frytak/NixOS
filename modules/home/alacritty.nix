{ config, lib, ... }:

let
    moduleConfig = config.modules.home.alacritty;
    esc = builtins.fromJSON ''"\u001b"'';
in

{
    options.modules.home.alacritty = {
        enable = lib.mkEnableOption "alacritty";
    };

    config = lib.mkIf moduleConfig.enable {
        programs.alacritty = {
            enable = true;
            settings = {
                keyboard.bindings = [
                    {
                        key = "Return";
                        mods = "Shift";
                        chars = "${esc}\r";
                    }
                    {
                        key = "Escape";
                        mods = "Control";
                        chars = "${esc}[27;5u";
                    }
                    {
                        key = "Escape";
                        mods = "Super";
                        chars = "${esc}[27;5u";
                    }
                ];
            };
        };
    };
}
