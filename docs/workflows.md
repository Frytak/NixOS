# Workflows

Step-by-step recipes. Every recipe ends with the same verification:

```sh
git add -A                                   # flakes ignore untracked files
nix fmt
nix eval --raw .#nixosConfigurations.BBM.config.system.build.toplevel.drvPath
nix eval --raw .#nixosConfigurations.Pavilion.config.system.build.toplevel.drvPath
nh os build . -H <Host>                       # for each host whose closure changed
```

Then commit (Conventional Commits; the hooks check formatting and the message)
and tell the user how to activate it: `./rebuild.sh` on the target host, or
`./rebuild.sh <Host>`. `git push` runs `nix flake check`, which builds every
host; expect it to take a while after an input update.

## Set up the dev shell and hooks

`cd /etc/nixos && direnv allow` once (or `nix develop` each time). Entering the
shell installs the git hooks into `.git/hooks` and puts `treefmt` and `prek`
(the hook runner) on PATH. Run a hook by hand with
`prek run --all-files` or `prek run --hook-stage pre-push --all-files`. To make
`git blame` skip the bulk reformat:
`git config blame.ignoreRevsFile .git-blame-ignore-revs`.

## Find option and package names

Don't guess option names. Look them up:

- `nix eval .#nixosConfigurations.BBM.options.services.<name> --apply builtins.attrNames`
- `nix search nixpkgs <name>` (stable) / `nix search nixpkgs-unstable <name>`
- `man configuration.nix`, `man home-configuration.nix`
- The `mcp-nixos` MCP server, if your harness has it (opencode does).

## Add a package

- For frytak on every host: `home.packages` in `users/frytak/default.nix`.
- Only on gaming / workstation hosts: `users/frytak/gaming.nix` /
  `users/frytak/workstation.nix`.
- Only on one machine: `home.packages` in `hosts/<Host>/home.nix`.
- System-wide (root needs it, or a service): `environment.systemPackages` in
  the relevant `modules/system/*.nix`.
- If it needs configuration, write a module instead (next recipe).
- Add a short comment if the package's purpose isn't obvious from its name
  (`zathura # PDF viewer (also needed for nvim LaTeX)`).

## Add a home-manager module

1. Create `modules/home/<name>.nix` (or `<name>/default.nix` if it has extra
   files) from the template in [architecture.md](architecture.md#template),
   using `config.modules.home.<name>`.
2. Add it to `imports` in `modules/home/default.nix`.
3. Enable it in `users/frytak/default.nix` (or the profile-gated file).
4. Config files that can't be expressed as Nix options go next to the module
   and are referenced by path (see `modules/home/ranger/`).

## Add a system module

1. Create `modules/system/<name>.nix` from the template. Decide: core (no
   `enable`), profile-driven (`enable` defaults to a profile), or hardware/opt-in
   (`enable` defaults to false, host enables it).
2. Add it to the right group in `imports` in `modules/system/default.nix`.
3. Update the module lists in [architecture.md](architecture.md) and, if it
   opens anything, [security.md](security.md).

## Add a profile

1. Add `lib.mkEnableOption` to `my.profiles` in `modules/system/profiles.nix`.
2. Default the relevant modules' `enable` to it.
3. Set it in each host that should have it.
4. Update the profile table in [architecture.md](architecture.md#profiles).

## Add a host

1. On the machine, after installing NixOS: copy
   `/etc/nixos/hardware-configuration.nix` into `hosts/<Host>/`.
2. Create `hosts/<Host>/default.nix` with `imports = [ ./hardware-configuration.nix ];`,
   `system.stateVersion` = the release it was installed with, `my.profiles`,
   hardware options (`modules.system.graphics`), and
   `home-manager.users.frytak.imports = [ ./home.nix ];`.
3. Create `hosts/<Host>/home.nix` with monitor/workspace rules in
   `modules.home.displayManagers.wayland.hyprland.extraConfig`.
4. Add `"<Host>"` to `genAttrs` in `flake.nix`.
5. Add the host's age key to `.sops.yaml` ([secrets.md](secrets.md#add-a-host-as-a-recipient)).
6. Document it in [hosts.md](hosts.md).

## Override or patch a package

1. Add an entry in `overlays/default.nix` using `prev.<pkg>.override` (build
   options) or `.overrideAttrs` (sources, patches, phases).
2. Comment what the override fixes or why the option is needed.
3. Build every host that uses the package: an overlay change causes a rebuild
   from source unless the result is cached.
4. Prefer `--replace-fail` in `substituteInPlace` so the build fails loudly when
   upstream changes the patched text.

## Use a package from unstable

Use `pkgs.unstable.<name>`. Only when stable lacks it or is too old for a
concrete reason; mention the reason in a comment unless it's an obviously
fast-moving tool.

## Add a flake input

1. Add it in `flake.nix` with `inputs.nixpkgs.follows = "nixpkgs"` (and
   `home-manager.follows` if it takes one).
2. Wire it in: an overlay in `flake.nix`, a NixOS module in `mkHost`, or a home
   module in `home-manager.sharedModules` (`modules/system/home_manager.nix`).
3. If the project has a Cachix cache, add the substituter and key in
   `modules/system/nix_settings.nix`.
4. `nix flake lock` adds only the new input. Commit `flake.nix` and
   `flake.lock` together: `build(flake): add <input>`.
5. Add it to the inputs table in [architecture.md](architecture.md#flake-inputs).

## Update inputs

1. Only when the user asks. `nix flake update` (all) or
   `nix flake update <input>` (one).
2. Build **both** hosts fully (`nh os build`), not just eval. Watch especially
   for: the Pavilion i2c-hid patch failing to apply on a new kernel, NVIDIA
   driver changes, renamed home-manager options.
3. Commit the lock on its own: `build(flake): update inputs`.
4. Tell the user a reboot is needed after an NVIDIA driver change before CUDA
   works again.

## Upgrade to a new NixOS release

1. In `flake.nix`, move `nixpkgs` (`nixos-YY.MM`), `home-manager`
   (`release-YY.MM`) and `nixvim` (`nixos-YY.MM`) to the new release together;
   a mismatched Nixvim or home-manager fails or warns at evaluation.
2. `nix flake update`, then evaluate both hosts and fix every error and
   deprecation warning that comes from this repo. Don't touch
   `system.stateVersion`/`home.stateVersion`.
3. Bump the defaults in `NixvimConfig`'s own `flake.nix` too, so it builds
   standalone on the same release.
4. Build both hosts (memory-heavy; Pavilion may not manage both at once).
5. Update the release in [architecture.md](architecture.md#flake-inputs).

## Debug a failed build or evaluation

- `nix eval ... --show-trace` for evaluation errors; the last frames that point
  into this repo are the relevant ones.
- `nix log <drv>` for a failed build.
- "path ... does not exist" for a file you just created: you forgot `git add`.
- An option "does not exist": check the module is in an `imports` list and the
  name is under `modules.system`/`modules.home`.

## Runtime checks (on the machine)

- `systemctl status <svc>`, `journalctl -u <svc> -b`
- `systemctl --user status <svc>` for home-manager services
- `nixos-option <path>` or `nix eval /etc/nixos#nixosConfigurations.$(hostname).config.<path>`
- Roll back: `sudo nixos-rebuild switch --rollback`, or pick an older
  generation in the boot menu.
