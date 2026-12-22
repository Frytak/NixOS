# ListenBrainz for the local MPD: scrobble plays (so its recommendations know
# what is listened to here) and pull its recommendation playlists into the
# library as a discovery folder that is replaced on every pull.
#
# Needs modules.home.rmpc.enableMpd, and the sops secret `listenbrainz/token`
# (from https://listenbrainz.org/settings/).
{
  config,
  lib,
  pkgs,
  ...
}:

let
  moduleConfig = config.modules.home.listenbrainz;
  mpd = config.services.mpd;
  tokenFile = config.sops.secrets."listenbrainz/token".path;
  keepPlaylistFile = "${mpd.playlistDirectory}/${moduleConfig.discovery.keepPlaylistName}.m3u";

  # Shared by music-discover, music-keep and music-upgrade; they must agree on the layout.
  layout = {
    MUSIC_DIR = mpd.musicDirectory;
    DISCOVER_SUBDIR = moduleConfig.discovery.directory;
    KEEP_SUBDIR = moduleConfig.discovery.keepDirectory;
  };

  musicKeep =
    pkgs.runCommand "music-keep"
      {
        nativeBuildInputs = [ pkgs.makeWrapper ];
        script = pkgs.writeShellScript "music-keep" (builtins.readFile ../../scripts/music-keep.sh);
      }
      ''
        makeWrapper $script $out/bin/music-keep \
          --prefix PATH : ${
            lib.makeBinPath [
              pkgs.coreutils
              pkgs.findutils
              pkgs.libnotify
            ]
          } \
          ${lib.concatStrings (lib.mapAttrsToList (k: v: "--set ${k} ${lib.escapeShellArg v} ") layout)} \
          --set KEEP_PLAYLIST_FILE ${lib.escapeShellArg keepPlaylistFile}
      '';

  musicUpgrade =
    pkgs.runCommand "music-upgrade"
      {
        nativeBuildInputs = [ pkgs.makeWrapper ];
        script = pkgs.writeShellScript "music-upgrade" (builtins.readFile ../../scripts/music-upgrade.sh);
      }
      ''
        makeWrapper $script $out/bin/music-upgrade \
          --prefix PATH : ${
            lib.makeBinPath [
              pkgs.coreutils
              pkgs.findutils
            ]
          } \
          ${lib.concatStrings (lib.mapAttrsToList (k: v: "--set ${k} ${lib.escapeShellArg v} ") layout)} \
          --set KEEP_PLAYLIST_FILE ${lib.escapeShellArg keepPlaylistFile}
      '';

  musicDiscover =
    pkgs.runCommand "music-discover"
      {
        nativeBuildInputs = [ pkgs.makeWrapper ];
        script = pkgs.writers.writePython3 "music-discover" {
          libraries = [ pkgs.python3Packages.mutagen ];
          # E501: long yt-dlp argument lines read better unwrapped.
          flakeIgnore = [ "E501" ];
        } (builtins.readFile ../../scripts/music-discover.py);
      }
      ''
        makeWrapper $script $out/bin/music-discover \
          --prefix PATH : ${lib.makeBinPath [ pkgs.yt-dlp ]} \
          ${lib.concatStrings (lib.mapAttrsToList (k: v: "--set ${k} ${lib.escapeShellArg v} ") layout)} \
          --set PLAYLIST_FILE ${lib.escapeShellArg "${mpd.playlistDirectory}/${moduleConfig.discovery.playlistName}.m3u"} \
          --set SOURCE_PATCH ${lib.escapeShellArg moduleConfig.discovery.source} \
          --set LISTENBRAINZ_TOKEN_FILE ${lib.escapeShellArg tokenFile} \
          --set-default STATE_DIR '${config.xdg.stateHome}/music-discover'
      '';
in

{
  options.modules.home.listenbrainz = {
    enable = lib.mkEnableOption "ListenBrainz scrobbling for MPD and the `music-keep`/`music-upgrade` commands";

    discovery = {
      download = lib.mkEnableOption ''
        the timer that downloads recommendations. Enable it on one host only:
        the discovery folder is synced, and two hosts replacing it would
        fight'';

      source = lib.mkOption {
        type = lib.types.str;
        default = "weekly-exploration";
        example = "daily-jams";
        description = ''
          Which ListenBrainz-generated playlist to download (its
          `source_patch`). Weekly Exploration is regenerated every Monday.
        '';
      };

      schedule = lib.mkOption {
        type = lib.types.str;
        default = "Mon 12:00";
        description = ''
          systemd OnCalendar expression for the pull. A run that finds the
          same playlist as last time does nothing, so a schedule more frequent
          than the source playlist only picks it up sooner.
        '';
      };

      directory = lib.mkOption {
        type = lib.types.str;
        default = "Discover";
        description = "Folder inside the music directory holding the current batch.";
      };

      playlistName = lib.mkOption {
        type = lib.types.str;
        default = "Discover";
        description = "MPD stored playlist listing the current batch.";
      };

      keepDirectory = lib.mkOption {
        type = lib.types.str;
        default = "Keep";
        description = "Folder inside the music directory holding tracks kept from discovery.";
      };

      keepPlaylistName = lib.mkOption {
        type = lib.types.str;
        default = "Keep";
        description = "MPD stored playlist listing tracks in the keep directory.";
      };
    };
  };

  config = lib.mkIf moduleConfig.enable (
    lib.mkMerge [
      {
        sops.secrets."listenbrainz/token" = { };

        services.listenbrainz-mpd = {
          enable = true;
          settings = {
            submission.token_file = tokenFile;
            mpd.address = "${mpd.dataDir}/socket";
          };
        };
        systemd.user.services.listenbrainz-mpd.Unit = {
          After = [ "sops-nix.service" ];
          Wants = [ "sops-nix.service" ];
        };

        home.packages = [
          musicKeep
          musicUpgrade
          musicDiscover
        ];

        modules.home.rmpc.extraGlobalKeybinds."F" =
          ''ExternalCommand(command: ["${lib.getExe' musicKeep "music-keep"}"], description: "Toggle keeping the current discovery track")'';
      }

      (lib.mkIf moduleConfig.discovery.download {
        systemd.user.services.music-discover = {
          Unit = {
            Description = "Download the ListenBrainz ${moduleConfig.discovery.source} playlist";
            After = [ "sops-nix.service" ];
            Wants = [ "sops-nix.service" ];
            # At most 8 retries a day; after that the next timer run tries again.
            StartLimitIntervalSec = "1d";
            StartLimitBurst = 8;
          };
          Service = {
            Type = "oneshot";
            ExecStart = lib.getExe' musicDiscover "music-discover";
            # Usually no network right after resume, or the playlist isn't
            # generated yet.
            Restart = "on-failure";
            RestartSec = "15min";
            Nice = 10;
          };
        };

        systemd.user.timers.music-discover = {
          Unit.Description = "Download ListenBrainz recommendations";
          Timer = {
            OnCalendar = moduleConfig.discovery.schedule;
            Persistent = true;
          };
          Install.WantedBy = [ "timers.target" ];
        };
      })
    ]
  );
}
