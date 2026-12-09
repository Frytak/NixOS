#!/usr/bin/env python3
"""Claude Code hook that records per-tmux-session status for an external watcher.

Runs on the Stop and Notification hook events. For Claude sessions running
inside a tmux session whose name starts with WATCHED_PREFIX, it writes
$XDG_STATE_HOME/claude-status/<name>.json (default ~/.local/state/...), where
<name> is the tmux session name with the prefix removed and unsafe characters
replaced. Every other session is ignored.

File format (one JSON object, replaced atomically on each write):
  version             1
  tmux_session        full tmux session name, e.g. "Dave - Crumb"
  state               "done" (Claude ended its turn) or "needs_input"
                      (blocked on a permission prompt or other question)
  event               hook event name: "Stop" or "Notification"
  notification_type   Notification only, e.g. "permission_prompt"; else null
  summary             Stop: the last assistant message, condensed;
                      Notification: the notification text
  updated_at          ISO 8601 UTC timestamp of this write
  updated_unix        the same time in Unix seconds
  seq                 increases by one on every write for this file
  has_pending_wakeups Stop only: true when background tasks (shell commands,
                      subagents, monitors, workflows, ...) are still in flight
                      or session crons/scheduled wakeups exist, so Claude will
                      start another turn by itself; false when nothing is
                      pending. null on Notification events and when Claude
                      Code does not report this.
  pending             the in-flight work behind has_pending_wakeups, [] when
                      none; each item is {"kind": "task", "type", "status",
                      "label"} or {"kind": "cron", "schedule", "recurring",
                      "label"}, with label clipped to PENDING_LABEL_MAX_CHARS
  claude_session_id   Claude Code session id
  cwd                 Claude's working directory

The hook never fails or blocks Claude: every error exits 0 without writing.
"""

import json
import os
import re
import subprocess
import sys
import tempfile
from datetime import datetime, timezone
from pathlib import Path

WATCHED_PREFIX = "Dave - "
TMUX = "@tmux@"
SUMMARY_MAX_CHARS = 500
PENDING_LABEL_MAX_CHARS = 120


def tmux_session_name() -> str:
    pane = os.environ.get("TMUX_PANE")
    if not pane or not os.environ.get("TMUX"):
        return ""
    try:
        result = subprocess.run(
            [TMUX, "display-message", "-p", "-t", pane, "#S"],
            capture_output=True,
            text=True,
            timeout=2,
            check=True,
        )
    except (OSError, subprocess.SubprocessError):
        return ""
    return result.stdout.strip()


def status_dir() -> Path:
    state_home = os.environ.get("XDG_STATE_HOME") or str(
        Path.home() / ".local" / "state"
    )
    return Path(state_home) / "claude-status"


def file_stem(session: str) -> str:
    stem = session[len(WATCHED_PREFIX) :].strip()
    stem = re.sub(r"[^A-Za-z0-9._-]+", "_", stem).strip("._")
    return stem or "unnamed"


def last_assistant_text(transcript_path: str) -> str:
    """Return the text of the last assistant message in a transcript JSONL."""
    if not transcript_path:
        return ""
    try:
        lines = Path(transcript_path).read_text(
            encoding="utf-8", errors="replace"
        ).splitlines()
    except OSError:
        return ""
    for line in reversed(lines):
        try:
            entry = json.loads(line)
        except json.JSONDecodeError:
            continue
        msg = entry.get("message") if isinstance(entry, dict) else None
        if not isinstance(msg, dict) or msg.get("role") != "assistant":
            continue
        content = msg.get("content")
        if isinstance(content, str) and content.strip():
            return content
        if isinstance(content, list):
            text = "\n".join(
                block.get("text", "").strip()
                for block in content
                if isinstance(block, dict) and block.get("type") == "text"
            ).strip()
            if text:
                return text
    return ""


def condense(text: str) -> str:
    text = re.sub(r"```[\s\S]*?```", "[code]", text)
    text = re.sub(r"\[([^\]]+)\]\([^)]+\)", r"\1", text)
    text = re.sub(r"(?m)^\s{0,3}#{1,6}\s+", "", text)
    text = re.sub(r"[`*_~]+", "", text)
    text = re.sub(r"\s+", " ", text).strip()
    if len(text) <= SUMMARY_MAX_CHARS:
        return text
    cut = text[: SUMMARY_MAX_CHARS - 1]
    space = cut.rfind(" ")
    if space > SUMMARY_MAX_CHARS // 2:
        cut = cut[:space]
    return cut.rstrip(" ,;:-") + "…"


def clip(text: object) -> str:
    text = re.sub(r"\s+", " ", str(text or "")).strip()
    if len(text) <= PENDING_LABEL_MAX_CHARS:
        return text
    return text[: PENDING_LABEL_MAX_CHARS - 1].rstrip() + "…"


def pending_work(data: dict) -> tuple[bool | None, list[dict]]:
    """Summarise the Stop input's background_tasks and session_crons.

    Returns (None, []) when Claude Code sent neither field.
    """
    tasks = data.get("background_tasks")
    crons = data.get("session_crons")
    if not isinstance(tasks, list) and not isinstance(crons, list):
        return None, []
    pending = [
        {
            "kind": "task",
            "type": task.get("type"),
            "status": task.get("status"),
            "label": clip(task.get("description") or task.get("command")),
        }
        for task in (tasks if isinstance(tasks, list) else [])
        if isinstance(task, dict)
    ] + [
        {
            "kind": "cron",
            "schedule": cron.get("schedule"),
            "recurring": cron.get("recurring"),
            "label": clip(cron.get("prompt")),
        }
        for cron in (crons if isinstance(crons, list) else [])
        if isinstance(cron, dict)
    ]
    return bool(pending), pending


def previous_seq(path: Path) -> int:
    try:
        seq = json.loads(path.read_text(encoding="utf-8")).get("seq", 0)
    except (OSError, json.JSONDecodeError, AttributeError):
        return 0
    return seq if isinstance(seq, int) else 0


def write_atomic(path: Path, record: dict) -> None:
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    fd, tmp = tempfile.mkstemp(dir=path.parent, prefix=".", suffix=".tmp")
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            json.dump(record, f, ensure_ascii=False, indent=2)
            f.write("\n")
        os.replace(tmp, path)
    except BaseException:
        Path(tmp).unlink(missing_ok=True)
        raise


def main() -> int:
    session = tmux_session_name()
    if not session.startswith(WATCHED_PREFIX):
        return 0

    try:
        data = json.loads(sys.stdin.read() or "{}")
    except json.JSONDecodeError:
        return 0
    if not isinstance(data, dict):
        return 0

    event = data.get("hook_event_name", "")
    notification_type = None
    has_pending_wakeups: bool | None = None
    pending: list[dict] = []
    if event == "Stop":
        state = "done"
        has_pending_wakeups, pending = pending_work(data)
        summary = condense(
            data.get("last_assistant_message")
            or last_assistant_text(data.get("transcript_path") or "")
        )
    elif event == "Notification":
        notification_type = data.get("notification_type") or None
        # idle_prompt repeats an earlier Stop about a minute later; keeping the
        # Stop record preserves its summary.
        if notification_type == "idle_prompt":
            return 0
        state = "needs_input"
        summary = condense(data.get("message") or "")
    else:
        return 0

    path = status_dir() / f"{file_stem(session)}.json"
    now = datetime.now(timezone.utc)
    record = {
        "version": 1,
        "tmux_session": session,
        "state": state,
        "event": event,
        "notification_type": notification_type,
        "summary": summary,
        "updated_at": now.isoformat(timespec="seconds").replace("+00:00", "Z"),
        "updated_unix": int(now.timestamp()),
        "seq": previous_seq(path) + 1,
        "has_pending_wakeups": has_pending_wakeups,
        "pending": pending,
        "claude_session_id": data.get("session_id"),
        "cwd": data.get("cwd"),
    }
    write_atomic(path, record)
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except Exception:
        raise SystemExit(0)
