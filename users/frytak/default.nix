# frytak's configuration on every host. What differs between hosts is gated on
# the host's profiles (osConfig.my.profiles.*) in the files imported below;
# things tied to one specific machine live in hosts/<host>/home.nix.
{ pkgs, inputs, osConfig, ... }:

{
    imports = [
        ./sops.nix
        ./gaming.nix
        ./workstation.nix
    ];

    home = {
        stateVersion = "25.05";
        username = "frytak";
        homeDirectory = "/home/frytak";
        sessionVariables = {
            EDITOR = "nvim";
            QT_QPA_PLATFORM = "wayland";
            GTK_USE_PORTAL = "1";
        };
    };

    home.packages = with pkgs; [
        xdg-utils # For apps to be able to interact with XDG
        swaynotificationcenter

        unar
        zip
        rsync

        cliphist

        fzf
        sshfs
        wineWow64Packages.waylandFull
        btop
        brightnessctl

        krita
        pinta
        kdePackages.kolourpaint

        discord
        qbittorrent
        telegram-desktop
        v4l-utils
        coppwr
        nautilus
        linux-wifi-hotspot
        zathura # PDF viewer (also needed for nvim LaTeX)
        ripgrep
        teams-for-linux
        tigervnc
        clapper
        unstable.codex
        lazygit
        unstable.opencode-desktop
        wireguard-tools
        proton-vpn
        unstable.antigravity-cli
        bitwarden-desktop
        wakeonlan

        (writeShellScriptBin "stay-awake"
            (builtins.readFile ../../scripts/stay-awake.sh))
        (writeShellScriptBin "wake-bbm"
            (builtins.readFile ../../scripts/wake-bbm.sh))
    ];

    programs = {
        direnv = {
            enable = true;
            enableBashIntegration = true;
            nix-direnv.enable = true;
        };

        bash = {
            enable = true;
            shellAliases.l = "eza -alh --icons always --git --group-directories-first";

            bashrcExtra = ''
                # Auto-start Hyprland on TTY1
                # Check the real tty rather than $XDG_VTNR: env vars like XDG_VTNR=1 leak into
                # tmux panes / SSH sessions, which would otherwise exec uwsm and die instantly.
                if [[ $- == *i* ]] && [ "$(tty)" = /dev/tty1 ] && uwsm check may-start -q; then
                    exec uwsm start hyprland-uwsm.desktop
                fi
            '';
        };

        tmux = {
            enable = true;
            terminal = "tmux-256color";
            escapeTime = 10;
            extraConfig = ''
                set -s extended-keys always
                set -s extended-keys-format csi-u
                set -as terminal-features 'xterm*:extkeys'
                set -as terminal-features 'alacritty*:extkeys'
                bind -n C-Escape send-keys -H 1b 5b 32 37 3b 39 75
                bind Escape send-keys -H 1b 5b 32 37 3b 39 75
            '';
        };

        eza = {
            enable = true;
            enableBashIntegration = false;
            icons = "always";
            extraOptions = [ "--group-directories-first" ];
            git = true;
        };

        obs-studio = {
            enable = true;
            plugins = with pkgs.obs-studio-plugins; [
                droidcam-obs
            ];
        };

        vicinae = {
            enable = true;
            systemd = {
                enable = true;
                autoStart = true;
            };

            settings = {
                font = {
                    family = "JetBrains Mono";
                };
                window = {
                    opacity = 0.9;
                };
                keybinds = {
                    "action.copy" = "control+C";
                };
            };

            extensions = with inputs.vicinae-extensions.packages.${pkgs.stdenv.hostPlatform.system}; [
                # TODO: uncomment when they decide to stop removing attrs randomly
                #bluetooth
                nix
                firefox
                hypr-keybinds
                wifi-commander
            ];
        };
    };

    modules.home = {
        frytak-nixvim.enable = true;
        git.enable = true;
        starship.enable = true;
        alacritty.enable = true;
        firefox.enable = true;
        ranger.enable = true;
        claude-code.enable = true;

        opencode = {
            enable = true;
            # Local model providers only make sense where Ollama actually runs.
            localOllama.enable = osConfig.services.ollama.enable;
        };

        noctalia = {
            enable = true;
            wallpaper = "/etc/nixos/wallpapers/misty_forest_1920x1080.png";
        };

        rmpc = {
            enable = true;
            enableMpd = true;
            enableMpdMpris = true;
        };

        # System information tool
        hyfetch = {
            enable = true;
            ascii = "bad_dragon";
        };

        displayManagers.wayland.hyprland = {
            enable = true;
            grimblast.enable = true;

            extraConfig = ''
                hl.bind(mod .. " + D", hl.dsp.exec_cmd("uwsm app -- vicinae toggle"))

                hl.on("hyprland.start", function()
                    hl.exec_cmd("uwsm app -- discord", { workspace = "special:7 silent" })
                    hl.exec_cmd("uwsm app -- Telegram", { workspace = "special:8 silent" })
                end)

                hl.window_rule({
                    match = { initial_class = "discord" },
                    workspace = "special:7 silent",
                })

                hl.window_rule({
                    match = { initial_class = "org.telegram.desktop" },
                    workspace = "special:8 silent",
                })

                -- rnvimr/ranger image previews (ueberzugpp) are separate xdg
                -- toplevels. Keep them floating, unfocusable and without
                -- decorations so they do not tile, steal focus or flash.
                hl.window_rule({
                    name = "ueberzugpp-preview",
                    match = { class = "ueberzugpp_.*" },
                    float = true,
                    no_focus = true,
                    no_initial_focus = true,
                    no_follow_mouse = true,
                    no_anim = true,
                    no_shadow = true,
                    border_size = 0,
                    rounding = 0,
                })
            '';
        };

        ssh = {
            enable = true;
            ssh-agent.enable = true;
            extraConfig = ''
            Host github.com
                User git
                IdentityFile ~/.ssh/id_ed25519_github
                IdentitiesOnly yes

            Host bbm BBM
                User frytak
            '';
        };
    };

    # Themes
    home.pointerCursor = {
        gtk.enable = true;
        package = pkgs.bibata-cursors;
        name = "Bibata-Modern-Classic";
        size = 11;
    };

    gtk = {
        enable = true;
        gtk4.theme = null;

        theme = {
            package = pkgs.tokyonight-gtk-theme;
            name = "Tokyonight-Dark";
        };

        iconTheme = {
            package = pkgs.adwaita-icon-theme;
            name = "Adwaita";
        };
    };
}
