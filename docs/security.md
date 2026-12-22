# Security

The security posture of both hosts, and rules for changing it. Any change that
touches something on this page needs a comment in the code explaining why, and
this page updated in the same commit.

## Threat model in one paragraph

Two personal machines on home and public networks. Remote access between them
goes over Tailscale. Nothing is meant to be reachable from the LAN or internet
except what is listed below. Secrets are encrypted in git with sops and only
decrypted at activation time, outside the Nix store.

## Network exposure

Firewall is on for both hosts. `tailscale0` is a **trusted interface**: every
port is open to tailnet peers. On other interfaces only these are open:

| What | Port(s) | Where it's opened | Why |
| --- | --- | --- | --- |
| OpenSSH | 22/tcp | `services.openssh` default | remote admin; keys only |
| Tailscale | 41641/udp | `services.tailscale.openFirewall` | WireGuard transport |
| Avahi/mDNS | 5353/udp | `services.avahi.openFirewall` | printer and LAN discovery |
| Steam | Remote Play, dedicated server, LAN transfer ports | `programs.steam.*.openFirewall` | gaming profile |
| Hotspot DHCP/DNS (Pavilion) | 67/udp, 53/udp+tcp on the Wi-Fi interface only | `modules/system/hotspot.nix` | NM's dnsmasq serves hotspot clients; nothing listens unless the hotspot is up |

Listening on all interfaces but **not** opened in the firewall (reachable only
via `tailscale0` or localhost): ntfy-sh (`:2586`), Syncthing (`:22000`
tcp+udp; discovery, relays and LAN announcements are off, peers are dialled at
their tailnet names, see `modules/home/syncthing.nix`).

Bound to localhost only: Ollama (`127.0.0.1:11434`), wayvnc on BBM
(`localhost:5900`). The Syncthing web UI is a Unix socket in its 0700 state
dir (`~/.local/state/syncthing/gui.sock`), so other local users cannot reach it.

Rules:
- Prefer reaching a service over Tailscale (already trusted) to opening a port.
- Bind new services to `127.0.0.1` unless something else needs them.
- Never add an interface to `trustedInterfaces` or set `firewall.enable = false`
  without the user asking.
- `checkReversePath = "loose"` is required by Tailscale exit nodes/subnet
  routing; don't set it to `false`.

## SSH

- `PasswordAuthentication = false`, `PermitRootLogin = "no"`, pubkey only.
- Tailscale SSH (`--ssh`) is enabled on both hosts; tailnet ACLs control it.
- `PermitTunnel = yes` only on Pavilion (`modules.system.openssh.permitTunnel`).
- The client config (`modules/home/ssh.nix`) sets explicit safe defaults:
  `ForwardAgent no`, no control master. Keep agent forwarding off by default.

## Privilege

- `frytak` is in `wheel` (sudo with password) and in `docker`, which is
  root-equivalent. `docker` is only meaningful where Docker is enabled.
- BBM: a polkit rule lets `wheel` suspend/hibernate without auth (needed from
  SSH, where no polkit agent exists). Keep such rules limited to explicit action
  IDs.
- Graphical polkit prompts come from Noctalia's built-in agent
  (`shell.polkit_agent` in `modules/home/noctalia/default.nix`); `hyprpolkitagent`
  only runs when Noctalia is disabled, so exactly one agent registers.
- The setuid `pkexec` wrapper (opt-in since NixOS 26.11) is enabled only with
  `modules.system.hotspot`, because wihotspot elevates create_ap through it.
  Every pkexec call still needs polkit admin authentication.
- **`/etc/nixos` is group-writable by `nixos_manager`** (`nixos_manager.nix`).
  Whatever is written there runs as root on the next rebuild, so membership in
  `nixos_manager` is effectively root. Only add trusted users to that group,
  and treat any process running as `frytak` (including AI agents) as able to
  change the system configuration.

## Nix

- Only flakes from `flake.lock`; binary caches are explicit substituters with
  pinned public keys (`modules/system/nix_settings.nix`). Never add a
  substituter without its `trusted-public-keys` entry, and never set
  `require-sigs = false`.
- `allowUnfree = true` globally. Don't add `allowInsecure`/`permittedInsecurePackages`
  without the user's OK and a comment naming the CVE/reason.
- The Nix store is world-readable: no secrets in strings, `writeText`,
  `environment.etc`, or service `Environment=`. Use sops paths or templates.

## Secrets

See [secrets.md](secrets.md). In short: sops + age, encrypted to the user key
and both host keys, decrypted to `/run/secrets` (system) or the user's
runtime dir/explicit paths (home).

## Checklist for a change

- [ ] Opens a port? Prefer Tailscale; if not, comment why it must be public.
- [ ] New service? Bound to localhost or tailscale, runs as its own user (the
      NixOS module default), hardening options not disabled.
- [ ] Handles a credential? Through sops, file mode `0400`/`0600`, correct owner.
- [ ] Grants a permission (group, polkit, sudo rule, capability)? Smallest scope,
      commented.
- [ ] Both hosts still evaluate.
