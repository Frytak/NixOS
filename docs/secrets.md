# Secrets

Secrets are managed with [sops-nix](https://github.com/Mic92/sops-nix) and age.

## Files and keys

- `secrets/secrets.yaml`: the only secrets file. Encrypted; values are
  unreadable without a key, key names are visible.
- `.sops.yaml`: who can decrypt. Every file matching `secrets/*.yaml` is
  encrypted to:
  - `frytak`: user age key at `~/.config/sops/age/keys.txt` (used by `sops` to
    edit, and by home-manager to decrypt user secrets);
  - `bbm`, `pavilion`: age keys derived from each host's
    `/etc/ssh/ssh_host_ed25519_key` (used by the NixOS module to decrypt system
    secrets, `modules/system/sops.nix`).

## Current secrets

Declared in `users/frytak/sops.nix` (home-manager, decrypted as frytak):

| Key | Used by |
| --- | --- |
| `bbm/ip`, `bbm/mac`, `bbm/port` | template `bbm-wol.env` (`~/.config/sops-nix/bbm-wol.env`), read by `wake-bbm` |
| `ssh/id_ed25519_github` | written to `~/.ssh/id_ed25519_github` (mode 0600), used for github.com |
| `github/nix-token` | template `nix-access-tokens.conf`, `!include`d by `~/.config/nix/nix.conf` to raise the GitHub API rate limit for flake fetches |

Declared in home modules (also decrypted as frytak):

| Key | Declared in | Used by |
| --- | --- | --- |
| `syncthing/<host>/cert`, `syncthing/<host>/key` (`bbm`, `pavilion`) | `modules/home/syncthing.nix` | the host's Syncthing key pair; the device IDs in `users/frytak/default.nix` are derived from these, so regenerating a pair means updating its ID there |
| `listenbrainz/token` | `modules/home/listenbrainz.nix` | `listenbrainz-mpd` (scrobbling) and `music-discover` |

Declared in `modules/system/hotspot.nix` (NixOS, decrypted with the host key;
only on hosts with `modules.system.hotspot` enabled, i.e. Pavilion):

| Key | Used by |
| --- | --- |
| `hotspot/ssid`, `hotspot/psk` | template `hotspot.env`, substituted by `networking.networkmanager.ensureProfiles` into the `Hotspot` NM profile |

## Rules for agents

- **You cannot and must not read secret values.** Don't run `sops -d`, `sops
  secrets/secrets.yaml`, or `cat` decrypted paths unless the user explicitly
  asks for that specific value. Editing `secrets/secrets.yaml` needs the user;
  ask them to run `sops secrets/secrets.yaml` and add the key.
- Never write a secret into a `.nix` file, a script, a commit message, or a log.
  This includes "harmless" ones like private IPs and MAC addresses.
- Reference secrets by path (`config.sops.secrets."x".path`) or through
  `sops.templates` with `config.sops.placeholder."x"`. Never interpolate a
  decrypted value at evaluation time; it would land in the world-readable store.
- Give secrets the narrowest `mode`/`owner` that works.

## Recipes

### Add a user secret (home-manager)

1. Ask the user to run `sops /etc/nixos/secrets/secrets.yaml` and add
   `<group>/<name>: <value>`.
2. Declare it in `users/frytak/sops.nix`:
   ```nix
   sops.secrets."<group>/<name>" = { };            # -> config.sops.secrets."<group>/<name>".path
   ```
   or with `path`/`mode` if a program expects it at a fixed location.
3. Consume it by path, or render a config file with `sops.templates`.

### Add a system secret (NixOS)

1. Same edit of `secrets/secrets.yaml`.
2. In the NixOS module that needs it:
   ```nix
   sops.defaultSopsFile = ../../secrets/secrets.yaml;   # once, if not set yet
   sops.secrets."<name>" = { owner = "<service user>"; mode = "0400"; };
   ```
3. Point the service at `config.sops.secrets."<name>".path` (e.g.
   `EnvironmentFile`, `passwordFile`).

### Add a host as a recipient

1. On the new host: `ssh-to-age < /etc/ssh/ssh_host_ed25519_key.pub`.
2. Add the key to `.sops.yaml` under `keys` and in `creation_rules`.
3. Re-encrypt: `sops updatekeys secrets/secrets.yaml` (needs the user's key).
