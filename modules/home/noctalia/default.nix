{
  config,
  osConfig ? { },
  lib,
  pkgs,
  ...
}:

let
  moduleConfig = config.modules.home.noctalia;

  browserMusicMpris = pkgs.writers.writePython3Bin "browser-music-mpris" {
    libraries = [ pkgs.python3Packages.dbus-next ];
    doCheck = false;
  } (builtins.readFile ../../../scripts/browser-music-mpris.py);

  # Set by modules/system/hotspot.nix; the tile toggles that NM profile.
  hotspot = osConfig.modules.system.hotspot or { enable = false; };

  # Set by modules/home/syncthing.nix; the plugin reads its GUI socket.
  syncthing = config.modules.home.syncthing;

  syncthingStatus =
    pkgs.runCommand "syncthing-status"
      {
        nativeBuildInputs = [ pkgs.makeWrapper ];
        script = pkgs.writers.writePython3 "syncthing-status" {
          # E501: the JSON field lists read better unwrapped.
          flakeIgnore = [ "E501" ];
        } (builtins.readFile ../../../scripts/syncthing-status.py);
      }
      ''
        makeWrapper $script $out/bin/syncthing-status \
          --set SYNCTHING_GUI_SOCKET ${lib.escapeShellArg config.services.syncthing.guiAddress}
      '';

  # Our plugins, each copied with its @placeholders@ filled in.
  plugins =
    lib.optionalAttrs hotspot.enable {
      hotspot = {
        "plugin.toml" = ./plugins/hotspot/plugin.toml;
        "shortcut.luau" = pkgs.replaceVars ./plugins/hotspot/shortcut.luau {
          inherit (hotspot) profileName;
        };
      };
    }
    // lib.optionalAttrs syncthing.enable (
      let
        statusCommand = lib.getExe' syncthingStatus "syncthing-status";
      in
      {
        syncthing = {
          "plugin.toml" = ./plugins/syncthing/plugin.toml;
          "format.luau" = ./plugins/syncthing/format.luau;
          "widget.luau" = ./plugins/syncthing/widget.luau;
          "service.luau" = pkgs.replaceVars ./plugins/syncthing/service.luau { inherit statusCommand; };
          "panel.luau" = pkgs.replaceVars ./plugins/syncthing/panel.luau {
            inherit statusCommand;
            deviceGlyphs = builtins.toJSON (lib.mapAttrs (_: device: device.glyph) syncthing.devices);
          };
        };
      }
    );

  # A Noctalia "path" plugin source: one subdirectory per plugin.
  pluginsDir = pkgs.runCommand "noctalia-plugins" { } (
    lib.concatStrings (
      lib.mapAttrsToList (
        plugin: files:
        ''
          mkdir -p $out/${plugin}
        ''
        + lib.concatStrings (
          lib.mapAttrsToList (name: source: ''
            cp ${source} $out/${plugin}/${name}
          '') files
        )
      ) plugins
    )
  );
in

{
  options.modules.home.noctalia = {
    enable = lib.mkEnableOption "Noctalia";

    wallpaper = lib.mkOption {
      description = "Whether to enable Noctalia wallpaper management.";
      type = lib.types.str;
      default = "";
    };

    appTheming.enable = lib.mkEnableOption "theming GTK and Qt apps with Noctalia's wallpaper-derived Material 3 palette";
  };

  config = lib.mkIf moduleConfig.enable (
    lib.mkMerge [
      {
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

              start = [
                "launcher"
                "wallpaper"
                "workspaces"
              ];
              center = [ "clock" ];
              end = [
                "media"
                "volume"
                "brightness"
                "battery"
                "bluetooth"
                "network"
              ]
              ++ lib.optional syncthing.enable "syncthing"
              ++ [
                "control-center"
                "session"
              ];
            };

            widget.syncthing = lib.mkIf syncthing.enable {
              type = "frytak/syncthing:status";
            };

            location = {
              address = "Stróże, Poland";
            };

            weather = {
              enabled = true;
            };

            # Calendar reminders (and any app sending expire_timeout 0)
            # otherwise stay on screen until dismissed; with
            # allow_permanent = false they close after Noctalia's default
            # 6 s and remain in the history panel. The empty-match regex
            # "^" makes this filter apply to every notification; all its
            # other fields keep their pass-through defaults.
            notification.filter.expire-permanent = {
              match_content = "^";
              allow_permanent = false;
            };

            calendar.account.frytak_google = {
              type = "google";
              name = "Frytak";
            };

            shell = {
              mpris.blacklist = [ "firefox" ];
              session.power.suspend = "systemctl suspend-then-hibernate";
              # Polkit authentication prompts (pkexec, e.g. wihotspot) are
              # drawn by the shell in its Material 3 style. The Hyprland
              # module skips hyprpolkitagent whenever Noctalia is enabled,
              # since only one agent can register per session.
              polkit_agent = true;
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

        # uwsm keeps XDG_SESSION_ID out of the systemd user environment and
        # writes it to this file instead. Without it Noctalia can't find its
        # logind session, so `loginctl lock-session`/`unlock-session` and its
        # logind brightness backend don't reach it. Either can be run by
        # frytak (e.g. over SSH) or root; other users need polkit admin auth.
        systemd.user.services.noctalia.Service.EnvironmentFile = "-%t/uwsm/env_session.conf";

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
      }

      # Noctalia regenerates GTK and Qt colour files from the wallpaper on
      # every palette change; the themes below only provide the widget
      # styling and load those files, so apps follow the shell's colours
      # without a rebuild.
      (lib.mkIf moduleConfig.appTheming.enable (
        let
          noctaliaMode = config.programs.noctalia.settings.theme.mode;
          hyprlandEnabled = config.modules.home.displayManagers.wayland.hyprland.enable;

          # qt6ct also registers itself under the qt5ct platform theme
          # name, so one QT_QPA_PLATFORMTHEME serves Qt 5 and Qt 6 apps;
          # each reads its own config pointing at the matching colour file.
          qtctSettings = qtct: {
            Appearance = {
              custom_palette = true;
              color_scheme_path = "${config.xdg.configHome}/${qtct}/colors/noctalia.conf";
              style = "Fusion";
              icon_theme = config.gtk.iconTheme.name;
              standard_dialogs = "xdgdesktopportal";
            };
          };
        in
        {
          # gtk3/gtk4 write noctalia.css and run Noctalia's apply.sh, which
          # @imports it from gtk-3.0/gtk.css and gtk-4.0/gtk.css; qt writes
          # qt5ct/qt6ct colors/noctalia.conf; hyprland writes
          # ~/.config/hypr/noctalia.lua (window border and group colours).
          programs.noctalia.settings.theme.templates.builtin_ids = [
            "gtk3"
            "gtk4"
            "qt"
          ]
          ++ lib.optional hyprlandEnabled "hyprland";

          # Loads the border colours from noctalia.lua; Hyprland watches
          # require()d files, so it reloads when Noctalia regenerates it.
          # Appended last so it overrides the colours set in the Hyprland
          # module. The template's own hook would append this call to
          # hyprland.lua, which is a read-only store symlink; it skips that
          # when the file already contains the literal `require("noctalia")`.
          # pcall keeps the config loading before Noctalia first writes the
          # file.
          modules.home.displayManagers.wayland.hyprland.extraConfig = lib.mkIf hyprlandEnabled (
            lib.mkAfter ''
              -- Noctalia Material 3 colours
              pcall(function() require("noctalia").apply_theme() end)
            ''
          );

          # Noctalia's GTK template is written for adw-gtk3 (libadwaita's
          # look for GTK 3 apps); the variant must match the shell's mode,
          # which apply.sh also sets through gsettings.
          gtk = {
            enable = true;
            theme = {
              package = pkgs.adw-gtk3;
              name = if noctaliaMode == "light" then "adw-gtk3" else "adw-gtk3-dark";
            };
            # apply.sh owns gtk-4.0/gtk.css (and replaces a read-only
            # symlink there); a GTK 4 theme would make home-manager write
            # that file too and fail activation once apply.sh has run.
            gtk4.theme = null;
          };

          qt = {
            enable = true;
            platformTheme.name = "qtct";
            qt5ctSettings = qtctSettings "qt5ct";
            qt6ctSettings = qtctSettings "qt6ct";
          };
        }
      ))

      (lib.mkIf (plugins != { }) {
        programs.noctalia.settings.plugins = {
          # Listing any source replaces Noctalia's defaults, so the
          # official and community catalogues are listed again.
          source = [
            {
              name = "official";
              kind = "git";
              location = "https://github.com/noctalia-dev/official-plugins";
            }
            {
              name = "community";
              kind = "git";
              location = "https://github.com/noctalia-dev/community-plugins";
            }
            {
              name = "nixos";
              kind = "path";
              location = "${pluginsDir}";
            }
          ];
          enabled = map (plugin: "frytak/${plugin}") (lib.attrNames plugins);
        };
      })

      (lib.mkIf hotspot.enable {
        programs.noctalia.settings = {
          # The Control Center shows at most 6 shortcuts. This is Noctalia's
          # default set with the hotspot tile in place of night light.
          control_center.shortcuts = map (type: { inherit type; }) [
            "wifi"
            "bluetooth"
            "caffeine"
            "frytak/hotspot:toggle"
            "notification"
            "power_profile"
          ];
        };
      })
    ]
  );
}
