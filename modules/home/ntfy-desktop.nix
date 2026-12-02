{ config, lib, pkgs, ... }:

let
    moduleConfig = config.modules.home.ntfy-desktop;

    # Called by `ntfy subscribe` once per message, with the message in NTFY_* variables.
    # Maps ntfy priority (1-5) to freedesktop urgency and falls back to the topic as title.
    notify = pkgs.writeShellScript "ntfy-desktop-notify" ''
        case "''${NTFY_PRIORITY:-3}" in
            1|2) urgency=low ;;
            5) urgency=critical ;;
            *) urgency=normal ;;
        esac
        exec ${lib.getExe' pkgs.libnotify "notify-send"} \
            --app-name=ntfy --urgency="$urgency" \
            "''${NTFY_TITLE:-$NTFY_TOPIC}" "$NTFY_MESSAGE"
    '';

    clientConfig = (pkgs.formats.yaml { }).generate "ntfy-client.yml" {
        subscribe = map (topic: { inherit topic; command = "${notify}"; }) moduleConfig.topics;
    };
in

{
    options.modules.home.ntfy-desktop = {
        enable = lib.mkEnableOption "desktop notifications for selected ntfy topics";

        topics = lib.mkOption {
            type = lib.types.listOf lib.types.str;
            default = [ ];
            example = [ "http://bbm:2586/power" ];
            description = "Full topic URLs (server and topic) to show as desktop notifications.";
        };
    };

    config = lib.mkIf (moduleConfig.enable && moduleConfig.topics != [ ]) {
        systemd.user.services.ntfy-desktop = {
            Unit = {
                Description = "Forward ntfy topics to desktop notifications";
                After = [ "graphical-session.target" ];
                PartOf = [ "graphical-session.target" ];
            };
            Service = {
                ExecStart = "${lib.getExe pkgs.ntfy-sh} subscribe --config ${clientConfig} --from-config";
                Restart = "always";
                RestartSec = 10;
            };
            Install.WantedBy = [ "graphical-session.target" ];
        };
    };
}
