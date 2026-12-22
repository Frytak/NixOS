# Architecture

How the configuration is put together, and where new things belong.

## Evaluation flow

```text
flake.nix
└─ mkHost "<Host>"  (nixosConfigurations.BBM, nixosConfigurations.Pavilion)
   ├─ modules/system            every NixOS module, imported on every host
   │  ├─ profiles.nix           declares my.profiles.*
   │  ├─ users.nix              declares users + their home-manager entry points
   │  └─ home_manager.nix       sharedModules = [ modules/home, nixvim, noctalia, sops-nix ]
   ├─ hosts/<Host>              picks profiles, sets hardware options, machine quirks
   │  └─ home.nix               added to home-manager.users.frytak.imports by the host
   ├─ home-manager NixOS module
   ├─ sops-nix NixOS module
   └─ { networking.hostName = "<Host>"; nixpkgs.overlays = [ ./overlays helium ]; }
```

The flake uses flake-parts. Besides `nixosConfigurations` it outputs, for
`x86_64-linux` only:

- `formatter` / `checks.treefmt`: treefmt with nixfmt, deadnix and statix. The
  nixfmt it runs is a wrapper that writes into the existing file, because
  stock nixfmt cannot keep the root owner of files in `/etc/nixos`.
- `checks.<Host>`: each host's `system.build.toplevel`, so `nix flake check`
  builds every system.
- `checks.pre-commit` and `devShells.default`, which installs the git hooks
  (see the Git section of `AGENTS.md`).

`mkHost` is generic: a host is a directory under `hosts/` plus its name in the
`genAttrs` list in `flake.nix`. `specialArgs` passes `self` and `inputs` to every
NixOS module; `home-manager.extraSpecialArgs` passes the same to home modules.

## Profiles

`my.profiles` (in `modules/system/profiles.nix`) describes what a machine is for:

| Profile | Turns on (via module defaults) | BBM | Pavilion |
| --- | --- | --- | --- |
| `desktop` | hyprland, sound, bluetooth, printers, fonts, documentation, desktop.nix (keyring, input-remapper) | yes | yes |
| `laptop` | laptop.nix (upower, power-profiles-daemon), hotspot | no | yes |
| `gaming` | system Steam; frytak's `users/frytak/gaming.nix` | yes | yes |
| `workstation` | docker, postgresql, mariadb, ollama; frytak's `users/frytak/workstation.nix` | yes | no |

An optional module's `enable` **defaults to** a profile, so a host can override
one feature without taking the whole profile. Pavilion does this for docker and
mysql:

```nix
my.profiles.workstation = false;           # implicit: not set
modules.system.docker.enable = true;
modules.system.databases.mysql.enable = true;
```

Home-manager code reads profiles and system options through `osConfig`, e.g.
`lib.mkIf osConfig.my.profiles.gaming` or
`localOllama.enable = osConfig.services.ollama.enable`.

## System modules (`modules/system/`)

Three kinds, all imported unconditionally by `modules/system/default.nix`:

- **Core** (no `enable` option, always on): `avahi`, `boot_loader`,
  `home_manager`, `locales`, `network_manager`, `nix_settings`, `nixos_manager`,
  `ntfy` (server; power notifications are opt-in), `openssh`, `sops`,
  `tailscale`, `users`.
- **Profile-driven** (`enable` defaults to a profile): `bluetooth`, `databases`,
  `desktop`, `docker`, `documentation`, `fonts`, `gaming`, `hotspot`, `hyprland`, `laptop`,
  `ollama`, `printers`, `sound`. `desktop.nix` and `laptop.nix` have no own
  option and are gated directly on the profile.
- **Hardware** (off by default, the host enables and parameterises it):
  `graphics` (NVIDIA with PRIME offload; host sets `intelBusId` or
  `amdgpuBusId`).

Options live under `modules.system.<name>`. A new module must be added to the
`imports` list in `modules/system/default.nix`.

### Template

```nix
# <One or two lines on what this is for, if the name doesn't say it.>
{ config, lib, ... }:

let
  moduleConfig = config.modules.system.<name>;
in
{
  options.modules.system.<name> = {
    enable = lib.mkEnableOption "<description>" // {
      default = config.my.profiles.<profile>;
    };
  };

  config = lib.mkIf moduleConfig.enable {
    # ...
  };
}
```

Add `pkgs` to the arguments only when the module uses it; deadnix removes
unused ones. Run `nix fmt` rather than matching the layout by hand.

Leave out the `// { default = ...; }` for a hardware or opt-in module.

## Home modules (`modules/home/`)

Every module here is loaded for every user through `home-manager.sharedModules`
and is **off by default** (`modules.home.<name>.enable`). Users opt in from
`users/<user>/default.nix`. Same template as above with
`config.modules.home.<name>`.

| Module | Purpose |
| --- | --- |
| `alacritty`, `starship`, `git`, `ranger`, `hyfetch` | terminal tools and their config |
| `displayManagers/wayland/hyprland` | Hyprland (Lua config), base keybinds; `extraConfig` is appended by users and hosts |
| `noctalia` | Noctalia shell + `browser-music-mpris` proxy (`scripts/browser-music-mpris.py`); `appTheming` themes GTK (adw-gtk3) and Qt (qt5ct/qt6ct) apps and Hyprland window borders with Noctalia's wallpaper palette; with `modules.system.hotspot` enabled it adds the `frytak/hotspot` Control Center tile (`noctalia/plugins/hotspot`); with `modules.home.syncthing` enabled it adds the `frytak/syncthing` bar widget + panel (`noctalia/plugins/syncthing`, data from `scripts/syncthing-status.py`) |
| `firefox` | Firefox profile `frytak`, extensions from `firefox-addons` input |
| `ssh` | client config with explicit defaults; `extraConfig` for host blocks |
| `claude-code` | Claude Code with declarative `settings.json`, ntfy hook (`scripts/claude-ntfy.py`), per-tmux-session status hook (`scripts/claude-status.py`) |
| `opencode` | opencode providers (remote + optional local Ollama), LSPs, MCP servers |
| `ntfy-desktop` | subscribe to ntfy topics and show them as desktop notifications |
| `rmpc` | rmpc music client, optional mpd + mpd-mpris; MPD playlists live in `~/Music/.playlists` (synced); `extraGlobalKeybinds` for other modules |
| `syncthing` | Syncthing over Tailscale only (no discovery/relays); device keys from sops, so device IDs (and panel glyphs) are fixed in `users/frytak/default.nix` |
| `listenbrainz` | `listenbrainz-mpd` scrobbler, `music-keep` (rmpc key `F`), `music-upgrade` (list/replace kept `[yt]` tracks); with `discovery.download` (BBM only) a weekly timer runs `music-discover` |
| `games` | Lutris, Bottles, protonup-ng; Proton compat-tools path for Steam |

External home modules also available: `modules.home.frytak-nixvim` (from the
`frytak-nixvim` input), `programs.noctalia` (noctalia input), `sops`
(sops-nix).

## Users

`modules/system/users.nix` is the one place that declares users, both the
system account and the home-manager entry point (`users/<user>/default.nix`).

- `users/frytak/default.nix`: config on every host. Profile-gated parts are in
  `gaming.nix` and `workstation.nix`, user secrets in `sops.nix`.
- `users/root/default.nix`: minimal (bash, nixvim, git, hyfetch).
- `hosts/<Host>/home.nix`: frytak's machine-only settings (monitors, input
  devices, autostart per workspace layout).

Hyprland config is composed from three sources, in this order: the base in
`modules/home/displayManagers/wayland/hyprland`, then
`users/frytak/default.nix`, then `hosts/<Host>/home.nix`, all via
`modules.home.displayManagers.wayland.hyprland.extraConfig` (type `lines`, so
they concatenate).

## Packages: stable, unstable, overlays

- `pkgs` is `nixos-26.11` with `allowUnfree = true`.
- `pkgs.unstable.<name>` is `nixos-unstable`, provided by `overlays/default.nix`.
  Use it only when the stable version is missing or too old for a concrete
  reason, e.g. fast-moving AI tools (`claude-code`, `opencode`, `ollama-cuda`).
- `nixpkgs-unstable` is also pinned in the system flake registry
  (`nix shell nixpkgs-unstable#foo` uses the locked revision).
- Overrides of nixpkgs packages go in `overlays/default.nix` with a comment
  saying what the override fixes.

## Flake inputs

| Input | Used for |
| --- | --- |
| `nixpkgs` (nixos-26.11) | everything |
| `nixpkgs-unstable` | `pkgs.unstable` |
| `home-manager` (release-26.11) | user config |
| `sops-nix` | secrets, system and home |
| `firefox-addons` | Firefox extensions |
| `frytak-nixvim` | the user's own Neovim config (separate repo, github:Frytak/NixvimConfig); built from our `pkgs` via its `lib.mkNixvim` |
| `nixvim` | not used directly; pins the Nixvim release `frytak-nixvim` builds with (must match nixpkgs' release) |
| `noctalia` | desktop shell |
| `vicinae-extensions` | launcher extensions |
| `helium` | Helium browser overlay |

Every input that takes nixpkgs follows ours. Binary caches for these inputs are
listed in `modules/system/nix_settings.nix`; a new input with its own Cachix
cache should add its substituter and key there.

## Scripts (`scripts/`)

Scripts are kept as real files so they can be linted and edited with tooling,
and are packaged by the module that uses them via `builtins.readFile`:

| Script | Packaged by | Purpose |
| --- | --- | --- |
| `stay-awake.sh` | `users/frytak/default.nix` | inhibit sleep for a duration |
| `wake-bbm.sh` | `users/frytak/default.nix` | Wake-on-LAN for BBM, reads sops template `bbm-wol.env` |
| `claude-ntfy.py` | `modules/home/claude-code.nix` | Claude Code hook → ntfy |
| `claude-status.py` | `modules/home/claude-code.nix` | Claude Code hook → `~/.local/state/claude-status/<session>.json` for tmux sessions named `Dave - …` (state, summary, pending background work; format in the script's docstring) |
| `browser-music-mpris.py` | `modules/home/noctalia/default.nix` | MPRIS proxy showing only music from Firefox |
| `music-discover.py` | `modules/home/listenbrainz.nix` | download a ListenBrainz recommendation playlist (yt-dlp, tagged `[yt]` in filename) into `~/Music/Discover`, replacing the previous batch |
| `music-keep.sh` | `modules/home/listenbrainz.nix` | toggle copying discovery tracks into `~/Music/Keep` (and update `Keep.m3u`) |
| `music-upgrade.sh` | `modules/home/listenbrainz.nix` | list kept `[yt]` tracks and graduate them to `~/Music` when manually upgraded to lossless files |
| `syncthing-status.py` | `modules/home/noctalia/default.nix` | Syncthing devices/folders as JSON over the GUI socket, for the `frytak/syncthing` Noctalia plugin |
| `resize-bbm-swap.sh` | not packaged | one-off, run from a live USB |

## Filesystem permissions on `/etc/nixos`

`modules/system/nixos_manager.nix` makes `/etc/nixos` owned by
`root:nixos_manager`, group-writable with SGID and default ACLs, on every
activation. `frytak` is in `nixos_manager`, so the repo is editable without
sudo. See [security.md](security.md) for what this implies.
