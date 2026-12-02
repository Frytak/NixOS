{ config, lib, pkgs, ... }:

let
    moduleConfig = config.modules.system.ollama;
in

{
    options.modules.system.ollama = {
        enable = lib.mkEnableOption "Ollama local LLM server (CUDA)" // { default = config.my.profiles.workstation; };

        contextLength = lib.mkOption {
            description = "Default context window (tokens) the Ollama server advertises.";
            type = lib.types.str;
            default = "32768";
            example = "16384";
        };
    };

    config = lib.mkIf moduleConfig.enable {
        services.ollama = {
            enable = true;
            package = pkgs.unstable.ollama-cuda;
            host = "127.0.0.1";
            port = 11434;
            environmentVariables = {
                OLLAMA_CONTEXT_LENGTH = moduleConfig.contextLength;

                # Essential for 8GB VRAM on RTX 3070 Ti:
                # Enables Flash Attention & halves KV cache VRAM usage
                OLLAMA_FLASH_ATTENTION = "1";
                OLLAMA_KV_CACHE_TYPE = "q8_0";

                # Prevents OpenCode's background title-generator from loading a second
                # model or allocating a duplicate 64k KV cache in your 8GB VRAM
                OLLAMA_MAX_LOADED_MODELS = "1";
                OLLAMA_NUM_PARALLEL = "1";
                OLLAMA_KEEP_ALIVE = "15m";
            };
        };

        systemd.services.ollama = {
            after = [ "nvidia-persistenced.service" ];
            wants = [ "nvidia-persistenced.service" ];
            serviceConfig = {
                Restart = "on-failure";
                RestartSec = 5;
            };
        };

        # Ollama probes for GPUs once at startup. After a resume the CUDA
        # context can be gone, so restart it to re-run GPU discovery.
        systemd.services.ollama-resume = {
            description = "Restart Ollama after resume so it re-probes the GPU";
            after = [
                "suspend.target"
                "hibernate.target"
                "hybrid-sleep.target"
                "suspend-then-hibernate.target"
            ];
            wantedBy = [
                "suspend.target"
                "hibernate.target"
                "hybrid-sleep.target"
                "suspend-then-hibernate.target"
            ];
            serviceConfig = {
                Type = "oneshot";
                ExecStart = "${pkgs.systemd}/bin/systemctl restart ollama.service";
            };
        };
    };
}
