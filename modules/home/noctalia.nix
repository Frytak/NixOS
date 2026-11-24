{ config, lib, pkgs, inputs, ... }:

let
    moduleConfig = config.modules.home.noctalia;

    browserMusicMpris = pkgs.writers.writePython3Bin "browser-music-mpris" {
        libraries = [ pkgs.python3Packages.dbus-next ];
        doCheck = false;
    } (builtins.readFile ../../scripts/browser-music-mpris.py);
in

{
    options.modules.home.noctalia = {
        enable = lib.mkEnableOption "Noctalia";

        wallpaper = lib.mkOption {
            description = "Whether to enable Noctalia wallpaper management.";
            type = lib.types.str;
            default = "";
        };
    };
    
    config = lib.mkIf moduleConfig.enable {
        programs.noctalia = {
            enable = true;

            systemd.enable = true;

            settings = {
                theme = {
                    mode = "dark";
                    source = "wallpaper";
                    wallpaper_scheme = "m3-tonal-spot";
                };

                wallpaper = {
                    enabled = true;
                    default.path = moduleConfig.wallpaper;
                    transition = [ "honeycomb" ];
                    directory = "/etc/nixos/wallpapers";
                };

                bar.main = {
                    panel_overlap = 0;

                    margin_ends = 5;
                    margin_edge = 0;

                    radius_top_left = 0;
                    radius_top_right = 0;

                    capsule = true;

                    start = ["launcher" "wallpaper" "workspaces"];
                    center = ["clock"];
                    end = ["media" "volume" "brightness" "battery" "bluetooth" "network" "control-center" "session"];
                };

                location = {
                    address = "Stróże, Poland";
                };

                weather = {
                    enabled = true;
                };

                calendar.account.frytak_google = {
                    type = "google";
                    name = "Frytak";
                };

                shell = {
                    mpris.blacklist = [ "firefox" ];
                    session.power.suspend = "systemctl suspend-then-hibernate";
                };

                idle = {
                    pre_action_fade_seconds = 0;
                    behavior = {
                        "screen-off" = {
                            enabled = true;
                            timeout = 600;
                            action = "screen_off";
                        };
                        suspend-then-hibernate = {
                            enabled = true;
                            timeout = 900;
                            action = "lock_and_suspend";
                        };
                    };
                };
            };
        };

        systemd.user.services.browser-music-mpris = {
            Unit = {
                Description = "MPRIS proxy exposing only music & YouTube Music videos from Firefox";
                After = [ "graphical-session.target" ];
                PartOf = [ "graphical-session.target" ];
            };
            Service = {
                ExecStart = "${browserMusicMpris}/bin/browser-music-mpris";
                Restart = "on-failure";
                RestartSec = 2;
            };
            Install = {
                WantedBy = [ "graphical-session.target" ];
            };
        };

        # https://docs.noctalia.dev/v5/compositor-settings/hyprland/
        modules.home.displayManagers.wayland.hyprland.extraConfig = ''
            hl.config({
                decoration = {
                    shadow = {
                        enabled = true,
                        range = 4,
                        render_power = 3,
                        color = 0xee1a1a1a,
                    },

                    blur = {
                        enabled = true,
                        size = 3,
                        passes = 2,
                        vibrancy = 0.1696,
                    },
                },
            })

            hl.layer_rule({
                name = "noctalia",
                match = {
                    namespace = "^noctalia-(bar-.+|notification|dock|panel|attached-panel|osd)$",
                },
                no_anim = true,
                ignore_alpha = 0.5,
                blur = true,
                blur_popups = true,
            })
        '';
    };
}
