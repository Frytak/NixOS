# Syncthing restricted to the tailnet. Every device is dialled at its MagicDNS
# name; global discovery, relays, LAN broadcasts and NAT traversal are off, so
# nothing leaves the tailnet and no firewall port has to be opened (tailscale0
# is a trusted interface, see docs/security.md).
#
# Each host's TLS key pair (and so its device ID) comes from sops, so the IDs
# below stay valid across reinstalls. Device IDs are hashes of the public
# certificate, not secrets.
{
  config,
  lib,
  osConfig,
  ...
}:

let
  moduleConfig = config.modules.home.syncthing;
  host = lib.toLower osConfig.networking.hostName;
in

{
  options.modules.home.syncthing = {
    enable = lib.mkEnableOption "Syncthing over Tailscale";

    devices = lib.mkOption {
      description = ''
        Every device folders are shared with, this host included, by tailnet
        (MagicDNS) name. Devices with `id = null` are left out, so a device can
        be listed before its ID is known.
      '';
      type = lib.types.attrsOf (
        lib.types.submodule {
          options = {
            id = lib.mkOption {
              type = lib.types.nullOr lib.types.str;
              description = "Syncthing device ID.";
            };
            glyph = lib.mkOption {
              type = lib.types.str;
              default = "devices";
              example = "device-laptop";
              description = "Tabler glyph for the device in the Noctalia Syncthing panel.";
            };
          };
        }
      );
      default = { };
    };

    folders = lib.mkOption {
      description = "Folders shared with every device in `devices`.";
      type = lib.types.attrsOf (
        lib.types.submodule {
          options = {
            path = lib.mkOption { type = lib.types.str; };
            ignorePatterns = lib.mkOption {
              type = lib.types.listOf lib.types.str;
              default = [ ];
            };
          };
        }
      );
      default = { };
    };
  };

  config = lib.mkIf moduleConfig.enable (
    let
      devices = lib.filterAttrs (_: device: device.id != null) moduleConfig.devices;
    in
    {
      sops.secrets = {
        "syncthing/${host}/cert" = { };
        "syncthing/${host}/key" = { };
      };

      services.syncthing = {
        enable = true;
        cert = config.sops.secrets."syncthing/${host}/cert".path;
        key = config.sops.secrets."syncthing/${host}/key".path;

        # The web UI has no password, and on 127.0.0.1 any local account or
        # service could use it to share any of frytak's files. A socket in
        # Syncthing's 0700 state dir is reachable by frytak only. To open the
        # UI in a browser: socat TCP-LISTEN:8384,bind=127.0.0.1 UNIX-CONNECT:<socket>
        guiAddress = "${config.xdg.stateHome}/syncthing/gui.sock";

        # Devices and folders added in the web UI are reverted on restart.
        overrideDevices = true;
        overrideFolders = true;

        settings = {
          options = {
            globalAnnounceEnabled = false;
            localAnnounceEnabled = false;
            relaysEnabled = false;
            natEnabled = false;
            urAccepted = -1;
            # All interfaces, but the firewall leaves 22000 closed everywhere
            # except tailscale0.
            listenAddresses = [
              "tcp://:22000"
              "quic://:22000"
            ];
          };

          devices = lib.mapAttrs (name: device: {
            inherit name;
            inherit (device) id;
            addresses = [
              "tcp://${name}:22000"
              "quic://${name}:22000"
            ];
          }) devices;

          folders = lib.mapAttrs (_: folder: {
            inherit (folder) path ignorePatterns;
            devices = lib.attrNames devices;
            # Deleted or replaced files are kept in .stversions for a while, so
            # a mistaken delete on one device can be undone from another.
            versioning = {
              type = "trashcan";
              params.cleanoutDays = "14";
            };
          }) moduleConfig.folders;
        };
      };

      # The key pair is copied from the sops-decrypted files before startup.
      systemd.user.services.syncthing.Unit = {
        After = [ "sops-nix.service" ];
        Wants = [ "sops-nix.service" ];
      };
    }
  );
}
