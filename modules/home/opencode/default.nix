{ config, lib, pkgs, ... }:

let
    moduleConfig = config.modules.home.opencode;

    ollamaUrl = "http://127.0.0.1:11434/v1";

    limit = {
        context = 32768;
        output = 8192;
    };

    # Helper to ensure OpenCode always enables native tool_call streaming for local models
    mkModel = { name, reasoning ? true, attachment ? true, customLimit ? limit }: {
        inherit name reasoning attachment;
        tool_call = true;
        temperature = true;
        limit = customLimit;
    };
in

{
    options.modules.home.opencode = {
        enable = lib.mkEnableOption "opencode";
        localOllama.enable = lib.mkEnableOption "providers for the local Ollama server (127.0.0.1:11434)";
    };

    config = lib.mkIf moduleConfig.enable {
        programs.opencode = {
            enable = true;
            package = pkgs.unstable.opencode;
            extraPackages = with pkgs; [
                jq
                ripgrep
                fd
                uv
                nodejs_22
                nixd
                nixfmt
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
                    ollama-torus = {
                        npm = "@ai-sdk/openai-compatible";
                        name = "Ollama (Remote Torus)";
                        options.baseURL = "http://localhost:11435/v1";
                        models = {
                            "gemma4-fixed".name = "Gemma4 31B";
                            "qwen3.8-fixed".name = "Qwen 3.8 27B";
                        };
                    };

                    litellm = {
                        npm = "@ai-sdk/openai-compatible";
                        name = "LiteLLM";
                        options.baseURL = "https://llm.ai.e-infra.cz/v1";
                        models = lib.genAttrs [ "agentic" "mini" "glm" "coder" "thinker" ] (name: { inherit name; });
                    };
                } // lib.optionalAttrs moduleConfig.localOllama.enable {
                    ollama-code = {
                        npm = "@ai-sdk/openai-compatible";
                        name = "Ollama (coding)";
                        options.baseURL = ollamaUrl;
                        models = {
                            "qwen3.5:9b" = mkModel {
                                name = "Qwen3.5 9B (local)";
                            };

                            "qwen3.6:35b-a3b" = mkModel {
                                name = "Qwen3.6 35B A3B (local)";
                                customLimit = { context = 65536; output = 16384; };
                            };
                        };
                    };

                    ollama-chat = {
                        npm = "@ai-sdk/openai-compatible";
                        name = "Ollama (uncensored)";
                        options.baseURL = ollamaUrl;

                        models = {
                            "huihui_ai/qwen3-abliterated:4b" = mkModel {
                                name = "Qwen3 Abliterated 4B (local)";
                            };

                            "huihui_ai/qwen3.5-abliterated:9b" = mkModel {
                                name = "Qwen3.5 Abliterated 9B (local)";
                            };

                            "huihui_ai/qwen3.6-abliterated:27b" = mkModel {
                                name = "Qwen3.6 Abliterated 27B (local)";
                            };
                        };
                    };
                };

                lsp = {
                    nixd = {
                        command = [ "nixd" ];
                        extensions = [ ".nix" ];
                        initialization = {
                            formatting.command = [ "nixfmt" ];
                        };
                    };
                };

                mcp = {
                    # NixOS packages, options, and Home Manager search
                    nixos = {
                        type = "local";
                        command = [ "${pkgs.unstable.mcp-nixos}/bin/mcp-nixos" ];
                        enabled = true;
                    };

                    ## PDF Reader MCP Server
                    #pdf-reader = {
                    #    type = "local";
                    #    command = [
                    #        "${pkgs.nodejs}/bin/npx"
                    #        "-y"
                    #        "@fabriqa.ai/pdf-reader-mcp"
                    #    ];
                    #    environment.PATH = "${pkgs.nodejs}/bin:${pkgs.bash}/bin:${pkgs.coreutils}/bin";
                    #    enabled = true;
                    #};

                    ## Web search & page scraping without API keys
                    #ddg-search = {
                    #    type = "local";
                    #    command = [
                    #        "${pkgs.uv}/bin/uvx"
                    #        "--no-managed-python"
                    #        "--python"
                    #        "${pkgs.python312}/bin/python3"
                    #        "duckduckgo-mcp-server"
                    #    ];
                    #    enabled = true;
                    #};

                    ## Headless browser automation
                    #playwright = {
                    #    type = "local";
                    #    command = [
                    #        "${pkgs.unstable.playwright-mcp}/bin/playwright-mcp"
                    #        "--headless"
                    #        "--browser"
                    #        "chromium"
                    #        "--executable-path"
                    #        "${pkgs.chromium}/bin/chromium"
                    #        "--no-sandbox"
                    #    ];
                    #    enabled = true;
                    #};
                };
            };
        };
    };
}
