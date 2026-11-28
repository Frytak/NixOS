{ config, lib, pkgs, inputs, ... }:

let
    moduleConfig = config.modules.home.opencode;

    deltaSolver = inputs.delta-solver.packages.${pkgs.stdenv.hostPlatform.system}.delta-solver;

    ollamaUrl = "http://127.0.0.1:11434/v1";

    limit = {
        context = 32768;
        output = 8192;
    };

pdfVisionMcp = pkgs.writers.writePython3Bin "pdf-vision-mcp" {
    libraries = with pkgs.python3Packages; [ pymupdf mcp ];
    flakeIgnore = [ "E501" ];
  } ''
    import os

    try:
        import pymupdf as fitz
    except ImportError:
        import fitz

    from mcp.server.fastmcp import FastMCP


    mcp = FastMCP("pdf-vision")


    @mcp.tool()
    def render_pdf_pages(pdf_path: str, pages: list[int], dpi: int = 150) -> list[str]:
        """Render 1-indexed PDF pages to PNG files so you can inspect charts, tables, or scans with the 'read' tool."""
        doc = fitz.open(os.path.expanduser(pdf_path))
        out_paths = []
        base = os.path.splitext(os.path.basename(pdf_path))[0]
        for p in pages:
            if 1 <= p <= len(doc):
                pix = doc[p - 1].get_pixmap(dpi=dpi)
                out_file = f"/tmp/{base}_page_{p}.png"
                pix.save(out_file)
                out_paths.append(out_file)
        return out_paths


    if __name__ == "__main__":
        mcp.run()
  '';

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
                                "ollama-torus"= {
                  "npm"= "@ai-sdk/openai-compatible";
                  "name"= "Ollama (Remote Torus)";
                  "options"= {
                    "baseURL"= "http://localhost:11435/v1";
                  };
                  "models"= {
                    "gemma4-fixed"= {
                      "name"= "Gemma4 31B";
                    };
                  };
                  "models"= {
                    "qwen3.8-fixed"= {
                      "name"= "Qwen 3.8 27B";
                    };
                  };
                };

                    "litellm" = {
                        "npm" = "@ai-sdk/openai-compatible";
                        "name" = "LiteLLM";
                        "options" = {
                            "baseURL" = "https://llm.ai.e-infra.cz/v1";
                        };

                        "models" = {
                            "agentic" = {
                                "name" = "agentic";
                            };
                            "mini" = {
                            "name" = "mini";
                            };
                            "glm" = {
                            "name"= "glm";
                            };
                            "coder"= {
                            "name"= "coder";
                            };
                            "thinker"= {
                            "name"= "thinker";
                            };
                        };
                    };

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

            "ollama-torus"= {
                  "npm"= "@ai-sdk/openai-compatible";
                  "name"= "Ollama (Remote Torus)";
                  "options"= {
                    "baseURL"= "http://localhost:11434/v1";
                  };
                  "models"= {
                    "gemma4-fixed"= {
                      "name"= "Gemma4 31B";
                    };
                  };
                };

                "ollama-chat" = {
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

                    ## Render specific PDF pages to PNG for Gemma Vision
                    #pdf-vision = {
                    #    type = "local";
                    #    command = [ "${pdfVisionMcp}/bin/pdf-vision-mcp" ];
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

            skills = {
                delta-solver = ''
---
name: Delta Solver
description: Use when working with the deltasolver MCP (Delta PK / Moodle). Covers finding courses, listing assignment deadlines, checking submission status, reading one assignment's details, and downloading assignment attachments to solve tasks. Explains the assignment_id vs cmid rule and the required time format.
---

# Delta Solver

`deltasolver` is a read-only MCP server for Delta PK
(`https://delta.pk.edu.pl`), the Moodle instance of Cracow University of
Technology. It exposes the authenticated student's courses, assignment
deadlines, and submission status, and it can save assignment attachments to
local disk. It cannot submit, edit, or delete anything in Delta.

Call the tools directly as `deltasolver.<tool_name>`. There is no
`deltasolver` subagent.

## Hard rules

1. **Never pass a `cmid` as an assignment id.**
   - `assignment_id` is Moodle's `assign.id`. It is the `instance` field of a
     calendar/action event and the `id` field of an assignment.
   - `cmid` is the course module id. It appears as `cmid` in assignment details
     and as the `id=` parameter of a Delta web URL. It is for links only.
   - If you pass a `cmid`, the tool returns an error that names the correct
     `assignment_id`. Retry with that value; do not guess.
2. **Every date argument must include an IANA zone in brackets.**
   - Correct: `2026-11-03T23:59:00[Europe/Warsaw]`
   - Wrong: `2026-11-03T23:59:00Z`, `2026-11-03T23:59:00+01:00`,
     `2026-11-03T23:59:00[Local]`, `2026-11-03`
3. **Do not convert returned timestamps.**
   - Tool output is already in the user's zone (default `Europe/Warsaw`) and
     includes the offset and zone name, e.g.
     `2026-11-04T23:59:00+01:00[Europe/Warsaw]`.
4. **Never invent ids, titles, or deadlines.** Use only values returned by the
   tools. If a value is missing, say so.
5. **The server never changes Delta.** Do not promise to submit work or change
   a grade. The only write it performs is saving downloaded attachments into a
   local cache directory.

## Tool map

| Tool | Use it for | Key output |
| --- | --- | --- |
| `get_user_courses` | Finding a `course_id`; "which courses am I in?" | `course_id`, `full_name`, `short_name`, `progress`, `starts_at`, `ends_at` |
| `list_my_assignments` | **Default entry point.** "What do I have to do?", "what is due?" | `assignment_id`, `course_name`, `title`, `due_at`, `overdue`, `submitted`, `graded` |
| `get_action_events` | Deadline calendar / action events only | `assignment_id`, `course_name`, `title`, `due_at`, `overdue`, `action`, `url` |
| `get_course_events` | Everything happening in specific courses | events with `due_at`/`starts_at`/`ends_at` |
| `get_assignment_details` | Everything about one assignment | `assignment` + `submission` objects |
| `download_assignment_files` | Reading or solving a task | absolute local `path` values for the attachments |

Prefer `list_my_assignments` over `get_action_events` when the user also cares
about submission status, because `list_my_assignments` already includes it.

## Workflows

### "What do I have to do?" / "What is due?"

```json
{ "name": "list_my_assignments", "arguments": {} }
```

The tool returns assignments sorted with upcoming deadlines first, then overdue
deadlines (most recent first), then assignments without a deadline. Preserve
that order.

Useful filters:

```json
{
  "name": "list_my_assignments",
  "arguments": {
    "course_ids": [2023],
    "since": "2026-10-01T00:00:00[Europe/Warsaw]",
    "until": "2026-12-31T23:59:59[Europe/Warsaw]",
    "include_status": true,
    "limit": 100
  }
}
```

- `include_status` defaults to `true`. Set it to `false` when the user only
  wants deadlines or when the call is slow.
- `limit` defaults to 50 (max 100). If `truncated` is `true`, say that the list
  is partial and narrow the filters instead of silently omitting rows.
- `since` defaults to 180 days ago. Pass an explicit date to include older
  assignments.
- `submitted: null` means the status could not be fetched. Do not present it as
  "not submitted".

### "Tell me about assignment X"

1. Find the row with `list_my_assignments` (or `get_action_events` /
   `get_course_events`) and take its `assignment_id`.
2. Call:

```json
{
  "name": "get_assignment_details",
  "arguments": { "assignment_id": 13792 }
}
```

The result has two objects:

- `assignment`: `assignment_id`, `cmid`, `course_id`, `course_name`, `title`,
  `description`, `attachments`, `due_at`, `opens_at`, `cutoff_at`, `url`.
- `submission`: `submitted`, `status`, `attempt_number`, `created_at`,
  `modified_at`, `graded`, `grading_status`, `locked`, `can_submit`,
  `can_edit`, `extension_due_at`, `files`.

Read `assignment.description` before answering questions about requirements.

Numeric grades are **not** available to student tokens. Report `graded` and
`grading_status`; do not invent a score.

### "Solve assignment X" / "Read the attached PDF"

1. Call `get_assignment_details` to read the requirements and list the
   attachments.
2. Call:

```json
{
  "name": "download_assignment_files",
  "arguments": { "assignment_id": 12043 }
}
```

3. Open each returned `path` with your file reader. PDFs, notebooks, source
   files, and text files can be read directly. For archives, list or extract
   them first.
4. Use the downloaded files and `assignment.description` as the source of
   truth. Do not guess the task from the title.

Options:

- `include_submission: true` also downloads the student's own uploaded files.
- `force: true` re-downloads even when a cached copy exists.
- `dest_dir` overrides the default cache directory for this call.
- `count: 0` means the assignment has no files. That is not an error.

Files are cached under `DELTA_DOWNLOAD_DIR` (default
`~/.cache/delta-solver`). Do not commit downloaded files unless the user asks.

### "What is happening in course Y?"

1. `get_user_courses` if you do not already know the `course_id`.
2. Call:

```json
{
  "name": "get_course_events",
  "arguments": {
    "course_ids": [2308],
    "since": "2026-10-01T00:00:00[Europe/Warsaw]"
  }
}
```

Omit `course_ids` to use every enrolled course. `since` defaults to 180 days
ago. This endpoint is not paginated; narrow the time window if the result is
large.

### "What is the deadline calendar?"

```json
{ "name": "get_action_events", "arguments": { "limit": 50 } }
```

`get_action_events` returns events that require action. For `assign` modules,
`assignment_id` is set and can be passed to `get_assignment_details`. For other
modules (quizzes, forums, ...), `assignment_id` is `null`; use `module` and
`url` to describe the event.

If `truncated` is `true`, page with:

```json
{
  "name": "get_action_events",
  "arguments": { "limit": 50, "after_event_id": 53533 }
}
```

where `53533` is the `last_event_id` from the previous response.

## Presenting results

When listing deadlines, use a Markdown table:

| # | Course | Assignment | Due | Status |
| --- | --- | --- | --- | --- |
| 1 | Systemy operacyjne | Laboratorium nr4 | 2026-11-04 23:59 | Not submitted |
| 2 | ASK | sprawozdania - lab04 | 2026-10-30 18:15 | Submitted |

Rules:

- Keep the tool's order (upcoming first, then overdue).
- Show the date as `YYYY-MM-DD HH:MM` in the user's zone. The offset is already
  correct; just drop the seconds and the bracketed zone for readability.
- Derive the status:
  - `submitted: false` and `overdue: true` → `Overdue`
  - `submitted: false` and `overdue: false` → `Not submitted`
  - `submitted: true` and `graded: true` → `Graded`
  - `submitted: true` and `graded: false` → `Submitted`
  - `submitted: null` → `Unknown`
- If `truncated` is `true`, add a line such as "Showing 50 of 81; narrow the
  filters to see the rest."
- Do not dump raw JSON unless the user asks for it.

## Error recovery

| Error message contains | Meaning | Action |
| --- | --- | --- |
| `Delta API error (invalidtoken)` | Token missing, expired, or revoked | Tell the user to regenerate `DELTA_TOKEN` in Delta → Preferences → Security → Web service tokens. Do not retry. |
| `Delta API error (nopermissions)` | Token lacks the capability | Explain that the token cannot read that data; do not retry. |
| `No assignment has assignment_id N. That value is a course module id` | A `cmid` was passed | Retry with the `assignment_id` named in the message. |
| `Delta API error (invalidparameter)` | Bad argument value/format | Check the time format and ids before retrying. |
| `Could not reach Delta` | Network/HTTP failure | Retry once, then report the failure. |
| `Delta returned HTTP ... instead of a file` | The attachment is not accessible with this token | Report it; do not write the body to disk or retry blindly. |
| `The attachment is N bytes, above the ... limit` | File exceeds the 50 MB per-file cap | Tell the user to download it manually from Delta. |
| `Refusing to download a non-Delta file URL` | Malformed attachment metadata | Report it; the server only downloads from `delta.pk.edu.pl`. |
| Empty list / `count: 0` | No matching items or no attachments | This is valid. Say there is nothing matching; do not treat it as an error. |

If a tool call fails, do not fabricate data. Report the error in one sentence
and, when the fix is actionable, say what the user should do.

## Examples

**User:** "Co mam do zrobienia w tym tygodniu?"

1. Call `list_my_assignments` with
   `since` = start of the week in `[Europe/Warsaw]` and `until` = end of the
   week.
2. Render the table, keeping the tool's order.
3. Mention overdue items separately if any.

**User:** "Pokaż szczegóły laboratorium 4 z SO."

1. Call `list_my_assignments` and find the row whose `course_name` contains
   `Systemy operacyjne` and whose `title` contains `lab04` / `Laboratorium nr4`.
2. Take its `assignment_id` (for example `13792`, **not** `235888`).
3. Call `get_assignment_details` with `assignment_id: 13792`.
4. Summarise the description, deadline, and submission status. Include the
   attachment names if the user needs the files.

**User:** "Rozwiąż laboratorium 1 z SO."

1. Call `list_my_assignments` with the `Systemy operacyjne` `course_id` and find
   the row whose title contains `Laboratorium nr 1`.
2. Take its `assignment_id` (for example `12043`).
3. Call `download_assignment_files` with `assignment_id: 12043`.
4. Read the returned PDF or notebook paths, then solve the task using the files
   and `assignment.description`.
5. Never pass the `cmid` from `assignment.cmid` as `assignment_id`.

**User:** "Czy oddałem projekt z ASK?"

1. Call `list_my_assignments` with the ASK `course_id`.
2. Find the project row.
3. Report `submitted` and `graded`; if `submitted: null`, say the status could
   not be checked.

## Do not

- Do not call `get_assignment_details` for every row of a list. Call it only
  for the assignment the user asked about.
- Do not pass `instance_id` or `cmid` as `assignment_id`.
- Do not use `get_course_events` when `list_my_assignments` would answer the
  question faster.
- Do not show HTML tags or raw Moodle field names to the user.
- Do not claim a numeric grade exists; the student token cannot read grade
  reports.
- Do not submit, edit, or delete anything. The server has no such tools.
- Do not download files for every assignment at once. Download only the
  assignment the user is working on.
- Do not commit or copy downloaded attachments into a repository unless the
  user asks.
- Do not print, paste, or store the `DELTA_TOKEN` value.
                '';
            };
        };
    };
}
