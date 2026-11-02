{ config, lib, pkgs, inputs, ... }:

let
    moduleConfig = config.modules.home.opencode;

    deltaSolver = inputs.delta-solver.packages.${pkgs.stdenv.hostPlatform.system}.delta-solver;

    ollamaUrl = "http://127.0.0.1:11434/v1";

    limit = {
        context = 32768;
        output = 8192;
    };

    # Helper to ensure OpenCode always enables native tool_call streaming for local models
    mkModel = { name, reasoning ? false, attachment ? false, customLimit ? limit }: {
        inherit name reasoning attachment;
        tool_call = true;
        temperature = true;
        limit = customLimit;
    };
in

{
    options.modules.home.opencode = {
        enable = lib.mkEnableOption "opencode with local Ollama models";
    };

    config = lib.mkIf moduleConfig.enable {
        programs.opencode = {
            enable = true;
            package = pkgs.unstable.opencode;
            extraPackages = with pkgs; [
                jq
                ripgrep
                fd
                nixd
                nixfmt-rfc-style
                statix
                manix
                nix-search-cli
                rust-analyzer
                pyright
                typescript-language-server
                bash-language-server
            ];

            settings = {
                share = "disabled";

                provider = {
                    ollama = {
                        npm = "@ai-sdk/openai-compatible";
                        name = "Ollama (coding)";
                        options.baseURL = ollamaUrl;
                        models = {
                            "qwen3:4b" = {
                                name = "Qwen3 4B (local, fast)";
                                inherit limit;
                            };
                            "qwen2.5-coder:7b" = {
                                name = "Qwen2.5-Coder 7B (local)";
                                inherit limit;
                            };
                            "gpt-oss:20b" = {
                                name = "GPT-OSS 20B (local)";
                                inherit limit;
                            };
                        };
                    };

                    ollama-chat = {
                        npm = "@ai-sdk/openai-compatible";
                        name = "Ollama (uncensored)";
                        options.baseURL = ollamaUrl;
                        models = {
                            "dolphin3:8b" = {
                                name = "Dolphin 3 8B (local, uncensored)";
                                inherit limit;
                            };
                            "huihui_ai/gpt-oss-abliterated:20b" = {
                                name = "GPT-OSS 20B abliterated (local, uncensored)";
                                inherit limit;
                            };
                        };
                    };
                };

                mcp = {
                    deltasolver = {
                        type = "local";
                        command = [ "${deltaSolver}/bin/delta_solver" ];
                        enabled = true;
                        environment.DELTA_TOKEN = "{file:~/.config/delta/token}";
                        timeout = 60000;
                    };

                    # NixOS packages, options, and Home Manager search
                    nixos = {
                        type = "local";
                        command = [ "uvx" "mcp-nixos" ];
                        enabled = true;
                    };

                    # Web search & page scraping without API keys
                    ddg-search = {
                        type = "local";
                        command = [ "uvx" "duckduckgo-mcp-server" ];
                        enabled = true;
                    };

                    # Headless browser automation
                    playwright = {
                        type = "local";
                        command = [ "npx" "-y" "@playwright/mcp@latest" "--headless" ];
                        enabled = true;
                    };
                };
            };
        };
    };
}
