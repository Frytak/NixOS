# Profiles describe what a machine is *for*. Hosts turn them on; modules use
# them as the default for their own `enable` option, so a host can still turn
# a single feature on or off without taking the whole profile, e.g.
#
#     my.profiles.workstation = false;        # no heavy stuff on this host...
#     modules.system.docker.enable = true;    # ...except docker
#
# Home-manager config reads them through `osConfig.my.profiles.*`.
{ lib, ... }:

{
    options.my.profiles = {
        desktop = lib.mkEnableOption "graphical desktop (Hyprland, sound, bluetooth, printing, fonts)";
        laptop = lib.mkEnableOption "laptop power management";
        gaming = lib.mkEnableOption "Steam and other games";
        workstation = lib.mkEnableOption "heavy software (creative suites, IDEs, local LLMs, databases, docker)";
    };
}
