# Wi-Fi hotspot that shares this machine's wired (or other non-Wi-Fi) uplink.
#
# The main path is a NetworkManager profile, toggled without root by
# `nmcli connection up|down <profileName>` (NixOS lets the networkmanager
# group control NM); the Noctalia Control Center tile in
# modules/home/noctalia/plugins/hotspot drives it. While it is up, the Wi-Fi
# card is an access point and can't also be a client.
#
# wihotspot (create_ap) stays installed for the one case NM can't do: sharing
# a Wi-Fi connection over a second, virtual Wi-Fi interface.
{
  config,
  lib,
  pkgs,
  ...
}:

let
  moduleConfig = config.modules.system.hotspot;
in

{
  options.modules.system.hotspot = {
    enable = lib.mkEnableOption "a NetworkManager Wi-Fi hotspot and wihotspot" // {
      default = config.my.profiles.laptop;
    };

    interface = lib.mkOption {
      description = "Wi-Fi interface the access point runs on.";
      type = lib.types.str;
      example = "wlo1";
    };

    profileName = lib.mkOption {
      description = "NetworkManager connection id of the hotspot.";
      type = lib.types.str;
      default = "Hotspot";
    };
  };

  config = lib.mkIf moduleConfig.enable {
    # The SSID and password are only known after decryption, so
    # ensureProfiles substitutes them from this env file when it writes the
    # profile to /run (root-only), never into the store.
    sops = {
      secrets = {
        "hotspot/ssid".sopsFile = ../../secrets/secrets.yaml;
        "hotspot/psk".sopsFile = ../../secrets/secrets.yaml;
      };
      templates."hotspot.env".content = ''
        HOTSPOT_SSID=${config.sops.placeholder."hotspot/ssid"}
        HOTSPOT_PSK=${config.sops.placeholder."hotspot/psk"}
      '';
    };

    networking.networkmanager.ensureProfiles = {
      environmentFiles = [ config.sops.templates."hotspot.env".path ];
      profiles.hotspot = {
        connection = {
          id = moduleConfig.profileName;
          type = "wifi";
          interface-name = moduleConfig.interface;
          autoconnect = false;
        };
        wifi = {
          mode = "ap";
          ssid = "$HOTSPOT_SSID";
          # Many Intel cards refuse to start an AP on 5 GHz (regulatory
          # "no-IR" channels), so stay on 2.4 GHz.
          band = "bg";
        };
        wifi-security = {
          key-mgmt = "wpa-psk";
          psk = "$HOTSPOT_PSK";
          # WPA2-only with CCMP; NM's AP default also offers WPA1/TKIP.
          proto = "rsn";
          pairwise = "ccmp";
          group = "ccmp";
          # Protected management frames break association for several
          # clients against Linux soft-APs; nmcli's own hotspot disables
          # them too.
          pmf = 1;
        };
        # NAT plus NM's dnsmasq for DHCP and DNS to clients.
        ipv4.method = "shared";
        ipv6.method = "ignore";
      };
    };

    # Clients need DHCP and DNS from NM's dnsmasq. Opened only on the Wi-Fi
    # interface; nothing listens on these ports there unless the hotspot is
    # up.
    networking.firewall.interfaces.${moduleConfig.interface} = {
      allowedUDPPorts = [
        53
        67
      ];
      allowedTCPPorts = [ 53 ];
    };

    environment.systemPackages = [ pkgs.linux-wifi-hotspot ];

    # wihotspot elevates create_ap with `pkexec`, which needs the setuid
    # wrapper (opt-in since NixOS 26.11). Each start still goes through a
    # polkit admin prompt.
    security.polkit.enablePkexecWrapper = true;
  };
}
