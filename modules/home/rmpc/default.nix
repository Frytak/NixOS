{
  config,
  lib,
  pkgs,
  ...
}:

let
  moduleConfig = config.modules.home.rmpc;
in

{
  options.modules.home.rmpc = {
    enable = lib.mkEnableOption "rmpc";
    enableMpd = lib.mkEnableOption "mpd";
    enableMpdMpris = lib.mkEnableOption "mpd-mpris";

    theme = lib.mkOption {
      description = "Theme for RMPC";
      type = lib.types.str;
      default = "frytak";
    };

    extraGlobalKeybinds = lib.mkOption {
      type = lib.types.attrsOf lib.types.str;
      default = { };
      example = {
        "F" = ''ExternalCommand(command: ["notify-send", "hi"])'';
      };
      description = "Extra entries for rmpc's global keybinds: key to RON action.";
    };
  };

  config = lib.mkIf moduleConfig.enable {
    home.packages = with pkgs; [
      mpc
      rmpc
    ];

    services.mpd-mpris = lib.mkIf moduleConfig.enableMpdMpris {
      enable = true;
    };

    services.mpd = lib.mkIf moduleConfig.enableMpd {
      enable = true;
      # .mpd holds per-host state (database, socket, queue) and must stay out
      # of the Syncthing music folder; see modules/home/syncthing.nix.
      dataDir = "${config.home.homeDirectory}/Music/.mpd";
      musicDirectory = "${config.home.homeDirectory}/Music";
      # Inside the music folder so Syncthing shares stored playlists between
      # hosts; the leading dot keeps MPD's scan and phone media scanners out.
      playlistDirectory = "${config.home.homeDirectory}/Music/.playlists";
      extraConfig = ''
        # Bind to a Unix socket for local, privileged client access
        bind_to_address "${config.home.homeDirectory}/Music/.mpd/socket"

        auto_update "yes"
        audio_output {
            type "pipewire"
            name "PipeWire Output"
            mixer_type "software"
        }
        input_cache {
            size "1 GB"
        }
      '';
    };

    home.sessionVariables = {
      MPD_HOST = lib.mkForce "${config.home.homeDirectory}/Music/.mpd/socket";
    };

    home.file.".config/rmpc/config.ron".source = pkgs.replaceVars ./config.ron.template {
      inherit (moduleConfig) theme;
      lyricsDirectory = "${config.home.homeDirectory}/Music";
      mpdSocket = "${config.home.homeDirectory}/Music/.mpd/socket";
      # Joined with the indentation of the global keybinds block in the template.
      extraGlobalKeybinds = lib.concatStringsSep "\n            " (
        lib.mapAttrsToList (
          key: action: "${builtins.toJSON key}: ${action},"
        ) moduleConfig.extraGlobalKeybinds
      );
    };

    home.file.".config/rmpc/themes/frytak.ron".source = ./themes/frytak.ron;
  };
}
