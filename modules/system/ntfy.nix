{ config, lib, pkgs, ... }:

let
    moduleConfig = config.modules.system.ntfy;
    powerConfig = moduleConfig.powerNotifications;
    host = config.networking.hostName;
    path = "export PATH=${lib.makeBinPath [ pkgs.coreutils pkgs.curl pkgs.iproute2 pkgs.gawk ]}";
    url = "http://127.0.0.1:${toString moduleConfig.port}/${powerConfig.topic}";

    # The phone subscribes to this host's own ntfy server, so a message published
    # while the network is down only arrives once the phone reconnects.
    notify = pkgs.writeShellScript "ntfy-power-notify" ''
        ${path}
        title="$1"; message="$2"; tags="$3"
        for _ in $(seq 1 10); do
            curl -fsS -m 3 -o /dev/null \
                -H "Title: $title" -H "Tags: $tags" -d "$message" "${url}" && exit 0
            sleep 1
        done
        exit 0
    '';

    # Peers (ip:port) holding an established connection to the ntfy server.
    subscribers = pkgs.writeShellScript "ntfy-subscribers" ''
        ${path}
        ss -Htn state established '( sport = :${toString moduleConfig.port} )' \
            | awk '$4 !~ /127\.0\.0\.1|\[::1\]/ { print $4 }' | sort
    '';

    # systemd-sleep hook. For suspend-then-hibernate it is called as:
    #   pre suspend-then-hibernate -> (timer wake) post suspend-then-hibernate -> pre hibernate -> post hibernate
    sleepHook = pkgs.writeShellScript "ntfy-power-sleep-hook" ''
        ${path}
        marker=/run/ntfy-power-s2h-woke
        case "$1/$2" in
            post/suspend-then-hibernate)
                # Either the user woke it, or the timer did and "pre hibernate" follows.
                touch "$marker"
                ;;
            pre/suspend|pre/suspend-then-hibernate|pre/hybrid-sleep)
                rm -f "$marker"
                ${notify} "${host} is going to sleep" "Suspending now." "zzz"
                ;;
            pre/hibernate)
                if [ -e "$marker" ]; then
                    # Timer wake from suspend just to hibernate: the phone's old connection
                    # is dead, so wait (bounded) for it to reconnect before publishing.
                    rm -f "$marker"
                    before="$(${subscribers})"
                    for _ in $(seq 1 ${toString powerConfig.hibernateWaitSec}); do
                        now="$(${subscribers})"
                        [ -n "$(comm -13 <(echo "$before") <(echo "$now"))" ] && break
                        sleep 1
                    done
                fi
                ${notify} "${host} is hibernating" "Powering down to hibernation." "floppy_disk"
                sleep 2
                ;;
        esac
    '';
in

{
    options.modules.system.ntfy = {
        enable = lib.mkEnableOption "Local ntfy-sh notification server";

        port = lib.mkOption {
            type = lib.types.port;
            default = 2586;
            description = "HTTP port for ntfy-sh (reachable on localhost and trusted interfaces like tailscale0).";
        };

        powerNotifications = {
            enable = lib.mkEnableOption "ntfy notifications on boot, resume, sleep and hibernation";

            topic = lib.mkOption {
                type = lib.types.str;
                default = "power";
                description = "ntfy topic to publish power state notifications to.";
            };

            hibernateWaitSec = lib.mkOption {
                type = lib.types.ints.unsigned;
                default = 60;
                description = "Max seconds to delay hibernation waiting for a subscriber to reconnect.";
            };
        };
    };

    config = lib.mkIf moduleConfig.enable (lib.mkMerge [
        {
            services.ntfy-sh = {
                enable = true;
                settings = {
                    base-url = "http://${lib.toLower config.networking.hostName}:${toString moduleConfig.port}";
                    listen-http = ":${toString moduleConfig.port}";
                    cache-duration = "24h";
                    keepalive-interval = "45s";
                };
            };
        }

        (lib.mkIf powerConfig.enable {
            systemd.services.ntfy-power-boot = {
                description = "ntfy notification on boot";
                after = [ "ntfy-sh.service" ];
                wants = [ "ntfy-sh.service" ];
                wantedBy = [ "multi-user.target" ];
                # Stay "active" after running so nixos-rebuild switch doesn't re-run it.
                restartIfChanged = false;
                serviceConfig = {
                    Type = "oneshot";
                    RemainAfterExit = true;
                    ExecStart = "${notify} '${host} is on' 'Booted up.' 'computer'";
                };
            };

            # Runs once the whole sleep operation has finished, i.e. after a real wake-up
            # (not on the intermediate timer wake of suspend-then-hibernate).
            systemd.services.ntfy-power-resume = let
                targets = [ "suspend.target" "hibernate.target" "hybrid-sleep.target" "suspend-then-hibernate.target" ];
            in {
                description = "ntfy notification on resume";
                after = targets;
                wantedBy = targets;
                serviceConfig = {
                    Type = "oneshot";
                    ExecStart = "${notify} '${host} is on' 'Woke up from sleep.' 'sunrise'";
                };
            };

            environment.etc."systemd/system-sleep/ntfy-power".source = sleepHook;
        })
    ]);
}
