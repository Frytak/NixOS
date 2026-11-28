{ config, lib, pkgs, ... }:

let
    moduleConfig = config.modules.home.claude-code;

    claudeNtfy = pkgs.writers.writePython3Bin "claude-ntfy" { doCheck = false; }
        (builtins.readFile ../../scripts/claude-ntfy.py);

    ntfyHook = [{
        hooks = [{
            type = "command";
            command = lib.getExe claudeNtfy;
        }];
    }];
in

{
    options.modules.home.claude-code = {
        enable = lib.mkEnableOption "Claude Code with declarative settings.json";
    };

    config = lib.mkIf moduleConfig.enable {
        # Keep the CLI available for `claude-ntfy --test`
        home.packages = [ claudeNtfy ];

        programs.claude-code = {
            enable = true;
            package = pkgs.unstable.claude-code;

            settings = {
                theme = "dark";

                hooks = {
                    Stop = ntfyHook;
                    Notification = ntfyHook;
                };
            };
        };

        # Replace the pre-existing, unmanaged settings.json instead of failing activation
        home.file."${config.programs.claude-code.configDir}/settings.json".force = true;
    };
}
