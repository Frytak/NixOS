{
  config,
  lib,
  pkgs,
  ...
}:

let
  moduleConfig = config.modules.home.claude-code;

  claudeNtfy = pkgs.writers.writePython3Bin "claude-ntfy" { doCheck = false; } (
    builtins.readFile ../../scripts/claude-ntfy.py
  );

  # Writes ~/.local/state/claude-status/<name>.json for tmux sessions named
  # "Dave - <name>", which the Muse agent polls over SSH; other sessions are
  # ignored. The file format is documented in scripts/claude-status.py.
  claudeStatus = pkgs.writers.writePython3Bin "claude-status" { doCheck = false; } (
    builtins.replaceStrings [ "@tmux@" ] [ (lib.getExe pkgs.tmux) ] (
      builtins.readFile ../../scripts/claude-status.py
    )
  );

  turnEndHooks = [
    {
      hooks =
        map
          (script: {
            type = "command";
            command = lib.getExe script;
          })
          [
            claudeNtfy
            claudeStatus
          ];
    }
  ];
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
          Stop = turnEndHooks;
          Notification = turnEndHooks;
        };
      };
    };

    # Replace the pre-existing, unmanaged settings.json instead of failing activation
    home.file."${config.programs.claude-code.configDir}/settings.json".force = true;
  };
}
