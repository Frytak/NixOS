{ inputs }:
_final: prev: {
  btop = prev.btop.override { cudaSupport = true; };

  bottles = prev.bottles.override { removeWarningPopup = true; };

  clapper = prev.clapper.overrideAttrs (oldAttrs: {
    buildInputs = (oldAttrs.buildInputs or [ ]) ++ [
      prev.gst_all_1.gst-plugins-good
      prev.gst_all_1.gst-plugins-bad
      prev.gst_all_1.gst-plugins-ugly
      prev.gst_all_1.gst-libav
    ];
  });

  # Prevent create_ap --list-running from mistaking unrelated processes that
  # reused a stale PID in /tmp/create_ap.* for a running hotspot (which locks
  # the SSID/password fields in wihotspot).
  linux-wifi-hotspot = prev.linux-wifi-hotspot.overrideAttrs (oldAttrs: {
    postPatch = (oldAttrs.postPatch or "") + ''
                  substituteInPlace ./src/scripts/create_ap \
                    --replace-fail \
                      'list_running_conf() {
          local x
          mutex_lock
          for x in /tmp/create_ap.*; do
              if [[ -f $x/pid && -f $x/wifi_iface && -d /proc/$(cat $x/pid) ]]; then
                  echo $x
              fi
          done
          mutex_unlock
      }' \
                      'list_running_conf() {
          local x pid
          mutex_lock
          for x in /tmp/create_ap.*; do
              if [[ -f $x/pid && -f $x/wifi_iface ]]; then
                  pid=$(cat "$x/pid")
                  if [[ -n "$pid" && -d /proc/$pid ]] && grep -qa "create_ap" "/proc/$pid/cmdline" 2>/dev/null; then
                      echo $x
                  fi
              fi
          done
          mutex_unlock
      }'
    '';
  });

  # Bitwarden's native module picks memfd_secret to hold its in-memory key
  # whenever the kernel offers it, and the kernel disables hibernation while
  # any memfd_secret area exists, which breaks suspend-then-hibernate for as
  # long as Bitwarden is logged in. keyctl keeps the key in the kernel keyring
  # instead: still unreadable by other processes, but not hidden from the
  # kernel itself (and so written to the hibernation image, like the rest of
  # the app's memory). A wrapper rather than overrideAttrs avoids rebuilding
  # Electron; the .desktop entry runs `bitwarden` through PATH, so it hits the
  # wrapper too.
  bitwarden-desktop = prev.symlinkJoin {
    inherit (prev.bitwarden-desktop) pname version meta;
    paths = [ prev.bitwarden-desktop ];
    nativeBuildInputs = [ prev.makeWrapper ];
    postBuild = ''
      wrapProgram $out/bin/bitwarden --set SECURE_KEY_CONTAINER_BACKEND keyctl
    '';
  };

  # Canon no longer serves this tarball, and the package is unfree, so neither
  # cache.nixos.org nor tarballs.nixos.org has a copy. The Wayback Machine
  # copy unpacks to the tree nixpkgs pins (same hash), so only the URL differs.
  cnijfilter_4_00 = prev.cnijfilter_4_00.overrideAttrs {
    src = prev.fetchzip {
      url = "https://web.archive.org/web/20190320052727id_/http://gdlp01.c-wss.com/gds/5/0100005515/01/cnijfilter-source-4.00-1.tar.gz";
      hash = "sha256-ys+/Fx7NWSD3Nbz2gObdINkkE9GglghSQUjh8UO/27g=";
    };
  };

  # 0.11.0 builds the list for "add album/artist to queue" from its client-side
  # cache, so only songs already loaded by scrolling over them get added.
  # 0.12.0 lets MPD resolve the album instead. Drop this once nixpkgs has
  # rmpc >= 0.12.0.
  rmpc = prev.rmpc.overrideAttrs (
    finalAttrs: _: {
      version = "0.12.0";
      src = prev.fetchFromGitHub {
        owner = "mierak";
        repo = "rmpc";
        rev = "v${finalAttrs.version}";
        hash = "sha256-eH4aKqqavhcycRxNob6m/nroDH2b0YOTnewpVzdoFMw=";
      };
      cargoDeps = prev.rustPlatform.fetchCargoVendor {
        inherit (finalAttrs) src;
        hash = "sha256-uHI0N6MCIhzio3RkjtloNUSa9ycRPCIjMq04q7MN+jk=";
      };
    }
  );

  # Packages from unstable
  unstable = import inputs.nixpkgs-unstable {
    system = prev.stdenv.hostPlatform.system;
    config.allowUnfree = true;
  };
}
