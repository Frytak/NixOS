{ lib, pkgs, systemName, inputs, ... }:

let
    USER = "frytak";
    HOME = "/home/" + USER;

    # God bless them https://stackoverflow.com/a/54505212/16454500
    recursiveMerge = attrList:
    let f = attrPath:
        lib.zipAttrsWith (n: values:
            if lib.tail values == []
                then lib.head values
            else if lib.all lib.isList values
                then lib.unique (lib.concatLists values)
            else if lib.all lib.isAttrs values
                then f (attrPath ++ [n]) values
            else lib.last values
        );
    in f [] attrList;
in

recursiveMerge [{
    imports = [ ./sops.nix ];

    home = {
        stateVersion = "25.05";
        username = USER;
        homeDirectory = HOME;
        sessionVariables = {
            EDITOR = "nvim";
            QT_QPA_PLATFORM = "wayland";
            GTK_USE_PORTAL = "1";
        };
    };

    programs = {
        direnv = {
            enable = true;
            enableBashIntegration = true;
            nix-direnv.enable = true;
        };

        bash = {
            enable = true;
            shellAliases.l = "eza -alh --icons always --git --group-directories-first";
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
    };

    programs.vicinae = {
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

    home.packages = with pkgs; [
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

        vesktop
        discord
        qbittorrent
        mgba
        telegram-desktop
        v4l-utils
        coppwr
        (prismlauncher.override {
            additionalLibs = [ libxkbcommon libdecor ];
        })
        nautilus
        android-studio
        inkscape
        linux-wifi-hotspot
        zathura # PDF viewer (also needed for nvim LaTeX)
        everest-mons
        ripgrep
        teams-for-linux
        tigervnc
        zulu25 # Java 25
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

    modules.home = {
        frytak-nixvim.enable = true;
        git.enable = true;
        starship.enable = true;
        alacritty.enable = true;
        firefox.enable = true;
        ranger.enable = true;
        opencode.enable = true;
        claude-code.enable = true;

        noctalia = {
            enable = true;
            wallpaper = import ./current-wallpaper.nix;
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

        games = {
            enable = true;
            steam.enable = true;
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

    programs.bash.bashrcExtra = ''
        # Auto-start Hyprland on TTY1
        # Check the real tty rather than $XDG_VTNR: env vars like XDG_VTNR=1 leak into
        # tmux panes / SSH sessions, which would otherwise exec uwsm and die instantly.
        if [[ $- == *i* ]] && [ "$(tty)" = /dev/tty1 ] && uwsm check may-start -q; then
            exec uwsm start hyprland-uwsm.desktop
        fi
    '';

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

    programs = {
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
    };
}

# System specific user configuration.
(if (systemName == "BBM") then
    {
        home.packages = with pkgs; [
            davinci-resolve
            figma-linux
            blender
            unstable.lmstudio
            unstable.ollama-cuda
            #unstable.osu-lazer
        ];

        services.wayvnc = {
            enable = true;
            autoStart = true;
            settings = {
                address = "localhost";
                port = 5900;
            };
        };
    }
else if (systemName == "Pavilion") then
    {
    }
else
    lib.warn "User `${USER}` has no configuration for system `${systemName}`."
    { }
)]
