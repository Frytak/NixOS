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
    mkModel = { name, reasoning ? true, attachment ? true, customLimit ? limit }: {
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
                        command = [ "${pkgs.unstable.mcp-nixos}/bin/mcp-nixos" ];
                        enabled = true;
                    };

                    # Web search & page scraping without API keys
                    ddg-search = {
                        type = "local";
                        command = [
                            "${pkgs.unstable.playwright-mcp}/bin/mcp-server-playwright"
                            "--headless"
                        ];
                        enabled = true;
                    };

                    # Headless browser automation
                    playwright = {
                        type = "local";
                        command = [
                            "${pkgs.uv}/bin/uvx"
                            "--python"
                            "${pkgs.python312}/bin/python3"
                            "duckduckgo-mcp-server"
                        ];
                        enabled = true;
                    };
                };
            };

            skills = {
                delta-solver = ''
                    ---
                    name: Delta Solver
                    description: Required when using the deltasolver MCP, calling get_action_events, get_course_events, or managing and solving Delta PK assignments.
                    ---

                    ## Workflow
                    You work in two stages:
                    - Information (plan) - you answer questions about upcoming assignments or already completed ones
                    - Solving (build) - you solve assignments that the user asked for

                    You can use `jq` to process the output from the `deltasolver` MCP

                    ### Information stage (plan)
                    If the user asks for the upcoming assignments you should use the `get_action_events`, which will return events that require action from the user, so usually assignments that are not yet completed.
                    If the user wants to see events that he already completed (for example to make you check if they are correct) you first need to get the user courses with `get_user_courses`. Then you can get assignments from specified courses using `get_course_events`. After that use `get_assignment` to fetch more information about the assignments and `get_submissions` to get information about user submissions.

                    #### Displaying a list of assignments
                    You should present a list of assignments in a table with a `title`, `deadline`, and other relevant information. Sort the data by importance, usually it will be the `deadline`.

                    ### Solving stage (build)
                    TODO: the MCP is not yet ready. You can only plan
                '';
            };
        };
    };
}
