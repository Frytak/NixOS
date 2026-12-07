{ config, pkgs, ... }:

{
  imports = [
    ./hardware-configuration.nix
  ];

  system.stateVersion = "25.05";

  my.profiles = {
    desktop = true;
    gaming = true;
    workstation = true;
  };

  home-manager.users.frytak.imports = [ ./home.nix ];

  modules.system = {
    graphics = {
      enable = true;
      intelBusId = "PCI:0:2:0";
    };
    ntfy.powerNotifications.enable = true;
  };

  # For OBS virtual camera
  boot.kernelModules = [ "v4l2loopback" ];
  boot.extraModulePackages = with config.boot.kernelPackages; [ v4l2loopback ];
  boot.extraModprobeConfig = ''
    options v4l2loopback devices=1 video_nr=1 card_label="OBS Cam" exclusive_caps=1
  '';

  # pkg.cloudflareclient.com keeps only recent releases in its apt pool and the
  # package is unfree (not in cache.nixos.org), so the version pinned by stable
  # nixpkgs stops downloading; unstable tracks the current release.
  services.cloudflare-warp = {
    enable = true;
    package = pkgs.unstable.cloudflare-warp;
  };

  services.resolved.enable = true;
  networking.nameservers = [
    "1.1.1.1"
    "1.0.0.1"
  ];
  networking.networkmanager.dns = "systemd-resolved";

  # For shell
  services.geoclue2.enable = true;

  programs.nix-ld.enable = true;

  boot.tmp.useTmpfs = true;

  security.polkit.enable = true;

  # Let wheel users suspend/hibernate without a password, also from SSH sessions
  # (polkit otherwise demands auth there, and SSH has no agent to provide it).
  security.polkit.extraConfig = ''
    polkit.addRule(function(action, subject) {
        if (subject.isInGroup("wheel") && [
            "org.freedesktop.login1.suspend",
            "org.freedesktop.login1.suspend-multiple-sessions",
            "org.freedesktop.login1.hibernate",
            "org.freedesktop.login1.hibernate-multiple-sessions"
        ].indexOf(action.id) >= 0) {
            return polkit.Result.YES;
        }
    });
  '';

  # Hibernate 15 min after suspend: idle suspend at 15 min -> hibernate at 30 min.
  systemd.sleep.settings.Sleep.HibernateDelaySec = "15min";

  # Wake on WLAN
  systemd.services.wowlan = {
    description = "Enable Wake on WLAN";
    after = [
      "network.target"
      "NetworkManager.service"
    ];
    wantedBy = [ "multi-user.target" ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = "${pkgs.iw}/bin/iw phy phy0 wowlan enable magic-packet";
    };
  };

  hardware.uinput.enable = true;

  hardware.sane.enable = true; # enables support for SANE scanners
}
