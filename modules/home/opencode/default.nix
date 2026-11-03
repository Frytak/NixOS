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

                    ## Core Rules & Constraints
                    - **Tool Namespace:** Always use `deltasolver.<tool_name>` directly. Do not look for a separate "deltasolver subagent".
                    - **Timezone Parameter Format:** When a tool requires a zoned datetime parameter (e.g., `since`), you **must** provide it in ISO-8601 format with an explicit IANA timezone string in brackets, like `2026-11-03T00:00:00[Europe/Warsaw]`. Never use `[Local]`.

                    ## Workflow
                    You work in two stages:
                    1. **Information (plan):** Answer questions about upcoming or completed assignments.
                    2. **Solving (build):** Solve assignments requested by the user.

                    You can use `jq` to process complex JSON output from the `deltasolver` MCP.

                    ### Information Stage (Plan)
                    - **Upcoming Assignments:** Call `deltasolver.get_action_events` to fetch incomplete tasks requiring user action.
                    - **Completed Assignments:** 
                      1. Call `deltasolver.get_user_courses` to fetch course IDs.
                      2. Call `deltasolver.get_course_events` for specific courses.
                      3. Call `deltasolver.get_assignment` for details and `deltasolver.get_submissions` for user submission status.

                    #### Displaying a List of Assignments
                    Present the list in a markdown table with columns: `#`, `Assignment`, `Deadline`, and `Status`. Sort the table strictly by the deadline (most urgent first).

                    ### Solving Stage (Build)
                    TODO: The MCP building environment is currently under development. Plan and outline code solutions safely.
                '';
            };
        };
    };
}
