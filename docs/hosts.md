# Hosts

Facts about each machine that an agent needs before touching hardware, power,
or host-specific config. Hardware details not listed here: read
`hosts/<Host>/hardware-configuration.nix` or ask the user; don't guess.

Never change `system.stateVersion` or `home.stateVersion`. They record the
release the machine was installed with, not the release it runs.

## BBM (desktop, `workstation`)

- **Profiles:** `desktop`, `gaming`, `workstation`.
- **stateVersion:** `25.05`.
- **GPU:** Intel iGPU (`PCI:0:2:0`) + NVIDIA RTX 3070 Ti 8 GB (`PCI:1:0:0`),
  PRIME offload. Run GPU apps with `nvidia-offload <cmd>`.
- **RAM:** 32 GB. Swap partition on `nvme1n1p3`, sized for hibernation
  (`scripts/resize-bbm-swap.sh` was the one-off to grow it).
- **Monitors:** `HDMI-A-1` (right, workspaces 1-3), `HDMI-A-2` (left,
  workspaces 4-6), both 1920x1080@60.
- **Power:** suspend-then-hibernate, `HibernateDelaySec = 15min`. Wheel users
  may suspend/hibernate without a password, also over SSH (polkit rule).
  Wake-on-WLAN (magic packet) via the `wowlan` service. Publishes power state to
  its own ntfy server (`modules.system.ntfy.powerNotifications`).
- **Network:** systemd-resolved with Cloudflare DNS (1.1.1.1), Cloudflare WARP
  enabled, Tailscale.
- **Services:** Ollama (CUDA, `127.0.0.1:11434`), Docker, PostgreSQL, MariaDB,
  wayvnc (localhost:5900, reach through SSH tunnel).
- **Other:** `v4l2loopback` for the OBS virtual camera, SANE scanners, uinput,
  `nix-ld`, `/tmp` on tmpfs.

## Pavilion (laptop)

- **Profiles:** `desktop`, `laptop`, `gaming`. No `workstation`: heavy software
  stays on BBM. Docker and MariaDB are enabled individually (for studies).
- **stateVersion:** `26.05`.
- **GPU:** AMD iGPU (`PCI:5:0:0`) + NVIDIA GTX 1650 (TU117M, `PCI:1:0:0`), PRIME
  offload. The GTX 1650 has no hardware AV1 decoding, so AV1 is disabled in
  Firefox.
- **Monitor:** `eDP-1` 1920x1080@60, workspaces 1-6.
- **Touchpad:** ELAN0718 over I2C-HID. Needs the out-of-tree patched
  `i2c_hid`/`i2c_hid_acpi` modules (`hosts/Pavilion/i2c-hid-patched.nix` +
  `patches/`), `psmouse` blacklisted, and udev rules keeping the AMD I2C
  controller and the touchpad out of runtime suspend. The patch is built
  against `config.boot.kernelPackages.kernel`; a kernel bump can break the
  patch, so build Pavilion after any nixpkgs update.
- **Other:** OpenTabletDriver, `PermitTunnel = yes` for SSH, `/tmp` cleaned on
  boot, `wl-kbptr`/`wlrctl` keyboard pointer control (`SUPER+M` submap).
- **Notifications:** subscribes to `http://bbm:2586/power` (BBM's power state)
  via `modules.home.ntfy-desktop`.

## Shared between hosts

- systemd-boot, EFI. NTFS supported.
- NetworkManager, firewall on (`checkReversePath = "loose"` for Tailscale).
- Tailscale with Tailscale SSH on both; BBM is reached by its MagicDNS name `bbm`.
- OpenSSH: keys only, no root login.
- ntfy server on port 2586 on both.
- Locale `en_US.UTF-8` with Polish/British formats, time zone `Europe/Warsaw`,
  keyboard layout `pl`.

## Adding a host

See [workflows.md](workflows.md#add-a-host).
