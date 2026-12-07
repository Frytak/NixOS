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

  # Packages from unstable
  unstable = import inputs.nixpkgs-unstable {
    system = prev.stdenv.hostPlatform.system;
    config.allowUnfree = true;
  };
}
